// NX Redux Mobile "CRT Even" effect: scanlines and an aperture grille that stay even at any scale.
// -----------------------------------------------------------------------------
// The scanline pattern repeats every whole number of screen rows: the one
// nearest the source line height. At a whole-number scale that is one scanline
// per source line; at a fractional scale the pattern no longer follows the
// lines, but every gap keeps the same depth and spacing. Brighter pixels fill
// the gaps in, as a wider beam does. The grille repeats every three screen
// pixels along the scanlines. Content is drawn sharp bilinear, so the preset
// needs LINEAR.
//
// A portrait picture is a vertical game on a turned tube: its scanlines run
// down the screen. OutputSize is the picture on screen; when its orientation
// differs from the frame's, the frame is taken as turned a quarter on screen.
// -----------------------------------------------------------------------------
// PARAMETERS
//
//   ce_scanlines   0.00 - 1.00  Gap darkness. 0 disables scanlines.
//   ce_bloom       0.00 - 1.00  How much bright pixels fill the gaps.
//   ce_pitch       0 / 2 - 6    Scanline period in screen pixels; 0 = auto.
//   ce_direction   0 / 1 / 2    Scanlines auto, horizontal, vertical.
//   ce_mask        0.00 - 1.00  Aperture grille strength. 0 disables it.
//   ce_brightness  0.50 - 2.00  Output gain over the darkening the patterns
//                               cause. 1.00 restores the average level.

#pragma parameter ce_scanlines  "Scanline darkness"        0.60 0.00 1.00 0.05
#pragma parameter ce_bloom      "Bright pixels fill gaps"  0.40 0.00 1.00 0.05
#pragma parameter ce_pitch      "Scanline period 0=auto"   0.00 0.00 6.00 1.00
#pragma parameter ce_direction  "Lines 0=auto 1=horiz 2=vert" 0.00 0.00 2.00 1.00
#pragma parameter ce_mask       "Aperture grille"          0.15 0.00 1.00 0.05
#pragma parameter ce_brightness "Brightness"               1.00 0.50 2.00 0.05

#define TAU 6.283185307
// The largest ce_pitch.
#define MAX_PERIOD 6.0
// Gap weight of row k of a period of p rows: 1 on the gap row, falling off
// within about a row whatever the period. A macro: both stages use it.
#define GAP(k, p) pow(max(0.5 + 0.5 * cos(TAU * (k) / (p)), 0.0), 0.5 * (p))

#if defined(VERTEX)

#if __VERSION__ >= 130
#define COMPAT_VARYING out
#define COMPAT_ATTRIBUTE in
#else
#define COMPAT_VARYING varying
#define COMPAT_ATTRIBUTE attribute
#endif

#ifdef GL_ES
// ESSL needs one precision per uniform shared by both stages.
#define COMPAT_PRECISION highp
#else
#define COMPAT_PRECISION
#endif

COMPAT_ATTRIBUTE vec4 VertexCoord;
COMPAT_ATTRIBUTE vec4 TexCoord;
COMPAT_VARYING vec2 vTexCoord;
COMPAT_VARYING vec2 vOut;
COMPAT_VARYING vec4 vScan;

uniform mat4 MVPMatrix;
uniform COMPAT_PRECISION vec2 OutputSize;
uniform COMPAT_PRECISION vec2 InputSize;

#ifdef PARAMETER_UNIFORM
uniform COMPAT_PRECISION float ce_pitch;
uniform COMPAT_PRECISION float ce_direction;
#else
#define ce_pitch 0.00
#define ce_direction 0.00
#endif

void main()
{
    gl_Position = MVPMatrix * VertexCoord;
    vTexCoord = TexCoord.xy;

    bool portrait = OutputSize.y > OutputSize.x;
    bool turned = portrait != (InputSize.y > InputSize.x);
    // The picture's size along the frame's own axes.
    vOut = turned ? OutputSize.yx : OutputSize;
    bool acrossRows = ce_direction > 1.5 ? false : ce_direction > 0.5 ? true : !portrait;
    // 1 when the frame's y axis runs across the scanlines.
    float axis = acrossRows != turned ? 1.0 : 0.0;
    float lineScale = axis > 0.5 ? vOut.y / InputSize.y : vOut.x / InputSize.x;

    float period = ce_pitch > 0.5 ? ce_pitch : max(2.0, floor(lineScale + 0.5));
    float sum = 0.0;
    for (float k = 0.0; k < MAX_PERIOD; k += 1.0) {
        if (k < period) sum += GAP(k, period);
    }
    // The period, its average gap weight, the axis and the line height.
    vScan = vec4(period, sum / period, axis, lineScale);
}

#elif defined(FRAGMENT)

#if __VERSION__ >= 130
#define COMPAT_VARYING in
#define COMPAT_TEXTURE texture
out vec4 FragColor;
#else
#define COMPAT_VARYING varying
#define FragColor gl_FragColor
#define COMPAT_TEXTURE texture2D
#endif

#ifdef GL_ES
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif
#define COMPAT_PRECISION highp
#else
#define COMPAT_PRECISION
#endif

uniform COMPAT_PRECISION vec2 TextureSize;
uniform COMPAT_PRECISION vec2 InputSize;
uniform sampler2D Texture;
COMPAT_VARYING vec2 vTexCoord;
COMPAT_VARYING vec2 vOut;
COMPAT_VARYING vec4 vScan;

#ifdef PARAMETER_UNIFORM
uniform COMPAT_PRECISION float ce_scanlines;
uniform COMPAT_PRECISION float ce_bloom;
uniform COMPAT_PRECISION float ce_mask;
uniform COMPAT_PRECISION float ce_brightness;
#else
#define ce_scanlines 0.60
#define ce_bloom 0.40
#define ce_mask 0.15
#define ce_brightness 1.00
#endif

#define GAMMA 2.2
// Rec. 709 luma weights.
#define LUMA vec3(0.2126, 0.7152, 0.0722)
// Source line heights, in screen pixels, over which scanlines fade out: content
// that dense drew no visible gaps on a tube.
#define FADE_LOW 1.25
#define FADE_HIGH 1.75

void main()
{
    vec2 scale = vOut / InputSize;

    // Sharp bilinear: whole texels inside, a one-pixel blend at their edges.
    vec2 texel = vTexCoord * TextureSize;
    vec2 centre = fract(texel) - 0.5;
    vec2 inner = 0.5 - 0.5 / max(scale, vec2(1.0));
    vec2 f = (centre - clamp(centre, -inner, inner)) * max(scale, vec2(1.0)) + 0.5;
    vec3 color = COMPAT_TEXTURE(Texture, (floor(texel) + f) / TextureSize).rgb;
    vec3 linear = pow(color, vec3(GAMMA));

    // Pixels from the picture edge: at a whole-number scale period and source
    // line then start together.
    vec2 pixel = vTexCoord * TextureSize / InputSize * vOut;
    bool alongX = vScan.z > 0.5;
    float across = alongX ? pixel.y : pixel.x;
    float along = alongX ? pixel.x : pixel.y;
    // Rounded: an interpolated varying may land a hair off the whole number.
    float period = floor(vScan.x + 0.5);
    float row = mod(floor(across), period);

    float luma = dot(linear, LUMA);
    float depth = ce_scanlines * smoothstep(FADE_LOW, FADE_HIGH, vScan.w) * (1.0 - ce_bloom * sqrt(luma));
    float scan = 1.0 - depth * GAP(row, period);

    float scanGain = 1.0 / (1.0 - depth * vScan.y);

    vec3 mask = vec3(1.0 - ce_mask);
    float column = mod(floor(along), 3.0);
    if (column < 0.5) mask.r = 1.0;
    else if (column < 1.5) mask.g = 1.0;
    else mask.b = 1.0;
    float maskGain = 3.0 / (3.0 - 2.0 * ce_mask);

    linear *= scan * scanGain * mask * maskGain * ce_brightness;
    FragColor = vec4(pow(clamp(linear, 0.0, 1.0), vec3(1.0 / GAMMA)), 1.0);
}

#endif
