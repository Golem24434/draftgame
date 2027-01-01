extends SceneTree
## Run from the project with --headless --script res://tools/export_notices.gd before compiling the installer.

func _initialize() -> void:
	var output := "res://export/windows"
	var error := DirAccess.make_dir_recursive_absolute(output)
	if error != OK:
		quit(error)
		return
	var file := FileAccess.open(output.path_join("Godot-License.txt"), FileAccess.WRITE)
	if file == null:
		quit(FileAccess.get_open_error())
		return

	file.store_string("Godot Engine\n\n" + Engine.get_license_text())
	for component in Engine.get_copyright_info():
		file.store_string("\n\n" + component.name)
		for part in component.parts:
			file.store_string("\n" + "\n".join(part.copyright) + "\nLicense: " + part.license)
	var licenses := Engine.get_license_info()
	for license_name in licenses:
		file.store_string("\n\n" + license_name + "\n" + licenses[license_name])
	file.close()
	quit()
