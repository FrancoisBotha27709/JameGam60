extends TextureRect
class_name Starfield

func set_brightness(value : float) -> void:
	var shader_material := material as ShaderMaterial
	if shader_material == null:
		push_warning("Starfield: no ShaderMaterial on this node.")
		return
	shader_material.set_shader_parameter("sky_brightness", value)