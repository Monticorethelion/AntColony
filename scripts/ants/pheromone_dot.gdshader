shader_type canvas_item;
render_mode blend_add;
// One pheromone stamp: instance colour picks the channel, alpha is the stamp strength.
varying vec4 v_col;
void vertex() {
	v_col = COLOR;
}
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float f = 1.0 - smoothstep(0.0, 1.0, d);   // soft round stamp
	COLOR = vec4(v_col.rgb, v_col.a * f);
}
