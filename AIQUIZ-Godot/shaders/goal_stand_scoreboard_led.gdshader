shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

// LED face of the goal stand scoreboard (GS_ScoreboardScreen). The board's
// SubViewport is sampled once per LED; each LED is a round emitter behind a
// glossy black face, grouped into cabinet modules with thin seams.
//
// Viewport textures have no mipmaps, so far away one screen pixel covers many
// board texels and a single tap shimmers. GoalStandScoreboard keeps a GPU mip
// chain of the board (board_mip1..7, each half the previous size); the board is
// sampled trilinearly from it by the pixel's footprint, and the dot / seam
// pattern only appears once an LED is several pixels wide.
//
// 掲示板の絵を読むところには、ピクセルごとに分かれる分岐（if / ?:）を置かない。読むのは textureLod だけ。
// 以前は、段（level）を if の並びで選んで texture() で読んでいた。ピクセルごとに分かれる分岐の内側の
// texture() は、GLSL では結果が未定義。0 段目と 1 段目の境目が掲示板の上に乗ったフレームで、NVIDIA の
// GPU（RTX 5070、ドライバー 621.x）が数秒止まり、ゲームごと落ちた（SSAO が有効なとき。SSAO があると、
// このシェーダーは深度の下準備のパスでも実行される）。縦 1300 ピクセル以上のウィンドウで、結果発表の
// カメラが勝者へ寄る途中（判定の 0.2 秒後）に、ちょうどこの境目を越えていた。
// 確かめる試験：tests/led_boundary_bootstrap.gd（境目をゆっくり通して描く）。

uniform sampler2D board : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip1 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip2 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip3 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip4 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip5 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip6 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip7 : source_color, filter_linear, repeat_disable;
uniform vec2 board_size = vec2(1400.0, 600.0);
uniform vec2 leds = vec2(448.0, 192.0);        // 2.5 cm pitch on the 11.2 x 4.8 m face
uniform vec2 module_leds = vec2(32.0, 32.0);
uniform float energy = 2.2;
uniform float black_level = 0.012;
uniform float dot_radius = 0.36;              // in LED cells

// 掲示板の絵と縮小版の 8 枚を全部読み、段（lod）に近い 2 枚にだけ重みを乗せる（重みの合計は 1）。
// 分岐で 2 枚を選ぶのと同じ結果になる。
vec3 filtered_board(vec2 uv, float lod) {
	vec3 color = textureLod(board, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod));
	color += textureLod(board_mip1, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod - 1.0));
	color += textureLod(board_mip2, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod - 2.0));
	color += textureLod(board_mip3, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod - 3.0));
	color += textureLod(board_mip4, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod - 4.0));
	color += textureLod(board_mip5, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod - 5.0));
	color += textureLod(board_mip6, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod - 6.0));
	color += textureLod(board_mip7, uv, 0.0).rgb * max(0.0, 1.0 - abs(lod - 7.0));
	return color;
}

void fragment() {
	vec2 du = dFdx(UV);
	vec2 dv = dFdy(UV);
	vec2 grid = UV * leds;
	vec2 cell = floor(grid);
	vec2 local = fract(grid);
	// Screen pixels per LED. Dots resolve from ~3 px, fully from ~6 px.
	vec2 fw = fwidth(grid);
	float led_fw = max(max(fw.x, fw.y), 1e-4);
	float px = 1.0 / led_fw;
	float resolve = smoothstep(3.0, 6.0, px);
	// 画面 1 ピクセルが掲示板の絵の何ピクセルにあたるか（2 倍ごとに 1 段）。
	float footprint = max(length(du * board_size), length(dv * board_size));
	float lod = clamp(log2(max(footprint, 1e-4)), 0.0, 7.0);
	vec3 smooth_color = filtered_board(UV, lod);
	// LED の粒と継ぎ目。分岐せずにいつも計算して、resolve で混ぜる（resolve が 0 なら、なめらかな絵のまま）。
	vec3 led_color = textureLod(board, (cell + 0.5) / leds, 0.0).rgb;
	float coverage = 3.14159 * dot_radius * dot_radius;
	float d = length(local - 0.5);
	float edge = max(0.06, led_fw);
	float dots = (1.0 - smoothstep(dot_radius - edge, dot_radius + edge, d)) / coverage;
	// Module seams, anti-aliased by the LED footprint.
	vec2 m = fract(grid / module_leds) * module_leds;
	vec2 to_edge = min(m, module_leds - m);
	float seam_dist = min(to_edge.x, to_edge.y);
	float seam = 1.0 - smoothstep(0.2, 0.2 + max(led_fw, 0.05), seam_dist);
	float mask = mix(1.0, dots * (1.0 - seam * 0.85), resolve);
	vec3 color = mix(smooth_color, led_color, resolve);
	// LEDs dim off-axis.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float angle = mix(0.55, 1.0, smoothstep(0.1, 0.8, facing));
	ALBEDO = vec3(black_level);
	ROUGHNESS = 0.28;
	SPECULAR = 0.45;
	METALLIC = 0.0;
	EMISSION = color * mask * energy * angle;
}
