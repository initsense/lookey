// Based on Mirror3D (https://github.com/Norodix/Mirror3D)
// Copyright (c) 2025 Joyless, Norodix — MIT License (see entities/mirror/LICENSE.md)
shader_type spatial;

render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque;

uniform vec4 color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 inactive_color : source_color = vec4(0.55, 0.6, 0.59, 1.0);
uniform float reflection_mix : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D mirror_texture_linear : source_color, filter_linear;
uniform sampler2D mirror_texture_nearest : source_color, filter_nearest;
uniform bool use_mirror_texture_linear = true;
// Sub-region (x, y, width, height) of the mirror's full [0..1] UV space rendered into the direct SubViewport.
uniform vec4 direct_uv_rect = vec4(0.0, 0.0, 1.0, 1.0);

uniform sampler2D distortion_texture : source_color, filter_linear_mipmap;
uniform float distortion_strength : hint_range(0, 100, 0.01) = 10.0;

// --- Border effect controls ---
uniform vec4 border_color : source_color = vec4(1.0, 0.0, 0.0, 1.0); // border RGBA
uniform float border_thickness : hint_range(0.0, 1.0) = 0.2; // size of border
uniform float smoothness : hint_range(0.001, 3.0) = 1.5; // fade softness

// --- Reflected views (glass seen inside other mirrors) ---
// Must match Mirror3D.MAX_REFLECTED_VIEWS.
const int MAX_REFLECTED_VIEWS = 8;
// A slot is shown only by the camera it was rendered for, so the camera must sit within this distance.
const float REFLECTED_MATCH_DISTANCE = 0.001;
// Each slot remembers the camera that draws it (an outer mirror's camera, or a middle mirror's
// reflected camera), and the glass shows the slot whose camera matches the one drawing it.
// Glass drawn by any other camera has no valid view and is hidden.
uniform bool use_reflected_views = false;
uniform vec3 reflected_observers[MAX_REFLECTED_VIEWS];
uniform sampler2D reflected_textures[MAX_REFLECTED_VIEWS] : source_color, filter_linear;
uniform vec4 reflected_border_colors[MAX_REFLECTED_VIEWS] : source_color;
uniform float reflected_mixes[MAX_REFLECTED_VIEWS];

int find_reflected_view(vec3 camera_position) {
    for (int i = 0; i < MAX_REFLECTED_VIEWS; i++) {
        if (distance(camera_position, reflected_observers[i]) <= REFLECTED_MATCH_DISTANCE) {
            return i;
        }
    }
    return -1;
}

vec4 sample_view(sampler2D view, vec2 uv) {
    if (use_mirror_texture_linear) {
        return texture(view, uv);
    }
    ivec2 view_size = textureSize(view, 0);
    ivec2 texel = clamp(ivec2(uv * vec2(view_size)), ivec2(0), view_size - ivec2(1));
    return texelFetch(view, texel, 0);
}

vec4 sample_reflected_view(int slot, vec2 uv) {
    if (slot == 0) return sample_view(reflected_textures[0], uv);
    if (slot == 1) return sample_view(reflected_textures[1], uv);
    if (slot == 2) return sample_view(reflected_textures[2], uv);
    if (slot == 3) return sample_view(reflected_textures[3], uv);
    if (slot == 4) return sample_view(reflected_textures[4], uv);
    if (slot == 5) return sample_view(reflected_textures[5], uv);
    if (slot == 6) return sample_view(reflected_textures[6], uv);
    return sample_view(reflected_textures[7], uv);
}

void vertex() {
    // Flip mirror horizontally
    UV.x = 1.0 - UV.x;
}

void fragment() {
    // Get correct UV for both sides
    vec2 uv = FRONT_FACING ? UV : vec2(1.0 - UV.x, UV.y);

    // --- Mirror sampling ---
    float distortion_offset = texture(distortion_texture, uv).r;
    distortion_offset = (distortion_offset * 2.0) - 1.0;

    vec4 mirror_sample = vec4(0.0, 0.0, 0.0, 1.0);
    vec4 frame_color = border_color;
    float active_mix = clamp(reflection_mix, 0.0, 1.0);
    if (use_reflected_views) {
        int slot = find_reflected_view(CAMERA_POSITION_WORLD);
        if (slot < 0) {
            discard;
        }
        active_mix = clamp(reflected_mixes[slot], 0.0, 1.0);
        frame_color = reflected_border_colors[slot];
        if (active_mix > 0.0) {
            vec2 distorted_uv = uv + (distortion_offset * distortion_strength / VIEWPORT_SIZE);
            mirror_sample = sample_reflected_view(slot, distorted_uv);
        }
    } else if (active_mix > 0.0) {
        vec2 crop_span = max(direct_uv_rect.zw, vec2(1e-4));
        vec2 tex_size = vec2(use_mirror_texture_linear
            ? textureSize(mirror_texture_linear, 0)
            : textureSize(mirror_texture_nearest, 0));
        vec2 full_quad_texels = max(tex_size / crop_span, vec2(1.0));
        vec2 distorted_uv = uv + (distortion_offset * distortion_strength / full_quad_texels);
        vec2 sample_uv = clamp((distorted_uv - direct_uv_rect.xy) / crop_span, vec2(0.0), vec2(1.0));
        mirror_sample = use_mirror_texture_linear
            ? texture(mirror_texture_linear, sample_uv)
            : texture(mirror_texture_nearest, sample_uv);
    }

    vec4 mirror_color = mirror_sample * color;
    vec4 glass_color = mix(vec4(inactive_color.rgb, 1.0), mirror_color, active_mix);

    // --- Border calculation ---
    float dist_x = min(UV.x, 1.0 - UV.x);
    float dist_y = min(UV.y, 1.0 - UV.y);
    float dist = min(dist_x, dist_y);

    float edge = 1.0 - smoothstep(0.0, border_thickness, dist);
    float border_alpha = smoothstep(0.0, smoothness, edge);

    // --- Combine mirror + border ---
    vec3 final_rgb = mix(glass_color.rgb, frame_color.rgb, border_alpha);
    float final_alpha = mix(glass_color.a, frame_color.a, border_alpha);

    ALBEDO = final_rgb;
    ALPHA  = final_alpha;
}
