class_name GDShaderLib
## 共用 GDShader 片段庫（iter-17）。
##
## 4.8 實測無 `add_geometry_instance_function`／無 public set_ngl_* API；
## 給 StandardMaterial3D 注入自定義頂點代碼的唯一可靠路徑：掛一份
## next_pass ShaderMaterial（shader 代碼寫徑向顫動頂點位移＋自帶片段輸出），
## 參數走 ShaderMaterial.set_shader_parameter。
##
## noise_wobble() 回傳一份可直接用的 ShaderMaterial（含代碼＋預設參數）。
## 注意：next_pass 等於多畫一遍——所以只給環帶加擾動、內焰不加
## （內焰要的是圓潤核心，抖了不像火；多一層也大glow 就多一份 bloom 能量）。

const RING_TEX := "res://assets/textures/fx/roar_ring.png"

const WOBBLE_X_TMPL := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded,
	depth_test_disabled;

uniform sampler2D %SAMPLER%;
uniform float u_time : hint_range(0.0, 10.0) = 0.0;
uniform float u_wobble_amount : hint_range(0.0, 0.2) = 0.05;
uniform float u_wobble_fade : hint_range(0.0, 1.0) = 1.0;


varying vec2 wob_uv;

void vertex() {
	wob_uv = UV;
	// 徑向角度＋時間的疊加波：3 個不同頻率 sin 乘加，避免規則紋。
	// 頻率 5/11/19：低頻（3/7/13）波谷全藏在機位背面的下半弧，截圖實測
	// 看不見——高頻讓可見上半弧也有明顯凹凸
	// GLSL ES 3.0（Godot 4）沒有 atan2，用 atan(y, x) 兩參數版
	float ang = atan(VERTEX.z, VERTEX.x);
	float r = length(VERTEX.xz);
	// 只顫動外圈（r≈1 的環帶），中心區不動
	float rim = smoothstep(0.4, 0.95, r);
	float wob =
		sin(ang * 5.0 + u_time * 6.0) * 0.5
		+ sin(ang * 11.0 - u_time * 4.0) * 0.3
		+ sin(ang * 19.0 + u_time * 9.0) * 0.2;
	VERTEX.xz += vec2(cos(ang), sin(ang)) * wob * u_wobble_amount * u_wobble_fade * rim;
}

void fragment() {
	// ★ 取樣也帶擾動：UV 不動的話環帶紋理「跟著頂點整體平移」，抖動
	// 被平移抵消，邊緣實測仍是平滑圓。UV 反向推回世界半徑＝頂點在
	// 紋理裡滑動，環帶才出現固定_fire舌_缺口與亮暗斑
	vec2 dir = normalize(VERTEX.xz + vec2(0.0001, 0.0));
	float rr = length(VERTEX.xz);
	float ang2 = atan(VERTEX.z, VERTEX.x);
	float rim2 = smoothstep(0.4, 0.95, rr);
	float wob2 =
		sin(ang2 * 5.0 + u_time * 6.0) * 0.5
		+ sin(ang2 * 11.0 - u_time * 4.0) * 0.3
		+ sin(ang2 * 19.0 + u_time * 9.0) * 0.2;
	vec2 push = dir * wob2 * u_wobble_amount * u_wobble_fade * rim2;
	vec4 tex = texture(%SAMPLER%, wob_uv - push * 0.5);
	if (tex.a < 0.05) {
		discard;
	}
	float glow_mix = 0.55 + 0.45 * wob2 * u_wobble_fade;
	ALBEDO = tex.rgb * vec3(0.9, 0.5, 0.25) * glow_mix;
	EMISSION = ALBEDO * 0.6;
	ALPHA = tex.a;
}
"""


## 一層「徑向 noise 顫動」覆蓋層（ShaderMaterial），給環帶的
## StandardMaterial3D.next_pass 用：原環帶正常畫，再疊一層抖動過的
## 環帶——輪廓不再是完美圓，亮度不翻倍（覆蓋層 albedo 暗、主體仍是原層）。
## ★ 4.8 實測踩坑：`source_albedo` hint 在「執行期 set 的 shader code」
## 路上不被接受（SHADER ERROR: Expected valid type hint，headless dummy
## 存儲與真渲染都拒）；改成顯式 uniform sampler2D＋呼叫端餵同一張環帶貼圖。
## 同理 `depth_test_always` 是非法 render mode（正確寫法 depth_test_disabled）。
static func noise_wobble() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = WOBBLE_X_TMPL.replace("%SAMPLER%", "wob_texture")
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("wob_texture", load(RING_TEX))
	sm.set_shader_parameter("u_time", 0.0)
	sm.set_shader_parameter("u_wobble_amount", 0.05)
	sm.set_shader_parameter("u_wobble_fade", 1.0)
	return sm
