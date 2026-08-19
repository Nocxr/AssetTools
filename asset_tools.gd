@tool
extends EditorPlugin


const MASTER_MATERIAL_PATH: String = "res://assets/materials/world_master.tres"
const INTERACTABLE_SCRIPT_PATH: String = "res://scripts/components/interactable.gd"
const RIGID_INTERACTABLE_SCRIPT_PATH: String = "res://scripts/components/rigid_interactable.gd"

const MENU_PREPARE_SCENE: int = 0
const MENU_PREPARE_INTERACTABLE: int = 1
const MENU_PREPARE_RIGID_INTERACTABLE: int = 2


var context_menu_plugin: AssetToolsContextMenu


func _enter_tree() -> void:
	context_menu_plugin = AssetToolsContextMenu.new()
	context_menu_plugin.editor_plugin = self

	add_context_menu_plugin(
		EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM,
		context_menu_plugin
	)


func _exit_tree() -> void:
	if context_menu_plugin != null:
		remove_context_menu_plugin(context_menu_plugin)
		context_menu_plugin = null


# ===================================================================
# PREPARE STANDARD / INTERACTABLE
# ===================================================================

func prepare_scene(
	blend_path: String,
	add_interactable: bool
) -> void:
	if not blend_path.ends_with(".blend"):
		push_warning("Asset Tools: Only .blend files are supported.")
		return

	var source_dir: String = blend_path.get_base_dir()
	var file_name: String = blend_path.get_file()
	var scene_name: String = file_name.get_basename()

	var folder_path: String = source_dir.path_join(scene_name)

	var scene_path: String = folder_path.path_join(
		scene_name + ".tscn"
	)

	if not _prepare_output_folder(folder_path, scene_path):
		return

	var base_scene: PackedScene = ResourceLoader.load(
		blend_path,
		"PackedScene",
		ResourceLoader.CACHE_MODE_REPLACE
	) as PackedScene

	if base_scene == null:
		push_error(
			"Asset Tools: Could not load imported .blend: " +
			blend_path
		)
		return

	var root: Node = base_scene.instantiate(
		PackedScene.GEN_EDIT_STATE_MAIN_INHERITED
	)

	if root == null:
		push_error(
			"Asset Tools: Could not create inherited scene from: " +
			blend_path
		)
		return

	root.name = scene_name

	if not _apply_world_material(root):
		root.free()
		return

	if add_interactable:
		if not _add_component(
			root,
			INTERACTABLE_SCRIPT_PATH,
			"Interactable"
		):
			root.free()
			return

	if not _save_scene(root, scene_path):
		root.free()
		return

	root.free()

	_refresh_filesystem()

	if add_interactable:
		print(
			"Asset Tools: Prepared interactable: ",
			scene_path
		)
	else:
		print(
			"Asset Tools: Prepared scene: ",
			scene_path
		)


# ===================================================================
# PREPARE RIGID INTERACTABLE
# ===================================================================

func prepare_rigid_interactable(
	blend_path: String
) -> void:
	if not blend_path.ends_with(".blend"):
		push_warning("Asset Tools: Only .blend files are supported.")
		return

	var source_dir: String = blend_path.get_base_dir()
	var file_name: String = blend_path.get_file()
	var scene_name: String = file_name.get_basename()

	var folder_path: String = source_dir.path_join(scene_name)

	var scene_path: String = folder_path.path_join(
		scene_name + ".tscn"
	)

	if not _prepare_output_folder(folder_path, scene_path):
		return

	# ------------------------------------------------------------
	# CHANGE IMPORT ROOT TYPE TO RIGIDBODY3D
	# ------------------------------------------------------------

	if not _set_import_root_type(
		blend_path,
		"RigidBody3D"
	):
		return

	var filesystem: EditorFileSystem = (
		EditorInterface.get_resource_filesystem()
	)

	# reimport_files() blocks until import completes.
	filesystem.reimport_files(
		PackedStringArray([blend_path])
	)

	# ------------------------------------------------------------
	# LOAD REIMPORTED BLEND
	# ------------------------------------------------------------

	var base_scene: PackedScene = ResourceLoader.load(
		blend_path,
		"PackedScene",
		ResourceLoader.CACHE_MODE_REPLACE
	) as PackedScene

	if base_scene == null:
		push_error(
			"Asset Tools: Could not load reimported .blend: " +
			blend_path
		)
		return

	# ------------------------------------------------------------
	# CREATE TRUE INHERITED SCENE
	# ------------------------------------------------------------

	var root: Node = base_scene.instantiate(
		PackedScene.GEN_EDIT_STATE_MAIN_INHERITED
	)

	if root == null:
		push_error(
			"Asset Tools: Could not create rigid inherited scene."
		)
		return

	if not root is RigidBody3D:
		push_error(
			"Asset Tools: Imported root is not a RigidBody3D."
		)
		root.free()
		return

	root.name = scene_name

	var rigid_body: RigidBody3D = root as RigidBody3D

	# ------------------------------------------------------------
	# WORLD MATERIAL
	# ------------------------------------------------------------

	if not _apply_world_material(rigid_body):
		rigid_body.free()
		return

	# ------------------------------------------------------------
	# RIGID INTERACTABLE COMPONENT
	# ------------------------------------------------------------

	if not _add_component(
		rigid_body,
		RIGID_INTERACTABLE_SCRIPT_PATH,
		"RigidInteractable"
	):
		rigid_body.free()
		return

	# ------------------------------------------------------------
	# COLLISION
	# ------------------------------------------------------------

	if not _add_convex_collision(rigid_body):
		push_warning(
			"Asset Tools: Rigid interactable was created, " +
			"but no collision shape could be generated."
		)

	# ------------------------------------------------------------
	# SAVE
	# ------------------------------------------------------------

	if not _save_scene(
		rigid_body,
		scene_path
	):
		rigid_body.free()
		return

	rigid_body.free()

	_refresh_filesystem()

	print(
		"Asset Tools: Prepared rigid interactable: ",
		scene_path
	)


# ===================================================================
# IMPORT SETTINGS
# ===================================================================

func _set_import_root_type(
	blend_path: String,
	root_type: String
) -> bool:
	var import_path: String = blend_path + ".import"

	if not FileAccess.file_exists(import_path):
		push_error(
			"Asset Tools: Import file not found: " +
			import_path
		)
		return false

	var config: ConfigFile = ConfigFile.new()

	var load_error: Error = config.load(
		import_path
	)

	if load_error != OK:
		push_error(
			"Asset Tools: Failed to load import settings: " +
			import_path
		)
		return false

	config.set_value(
		"params",
		"nodes/root_type",
		root_type
	)

	var save_error: Error = config.save(
		import_path
	)

	if save_error != OK:
		push_error(
			"Asset Tools: Failed to save import settings: " +
			import_path
		)
		return false

	return true


# ===================================================================
# OUTPUT FOLDER
# ===================================================================

func _prepare_output_folder(
	folder_path: String,
	scene_path: String
) -> bool:
	if not DirAccess.dir_exists_absolute(folder_path):
		var mkdir_error: Error = (
			DirAccess.make_dir_absolute(folder_path)
		)

		if mkdir_error != OK:
			push_error(
				"Asset Tools: Failed to create folder: " +
				folder_path
			)
			return false

	if FileAccess.file_exists(scene_path):
		push_error(
			"Asset Tools: Scene already exists: " +
			scene_path
		)
		return false

	return true


# ===================================================================
# MATERIAL
# ===================================================================

func _apply_world_material(
	root: Node
) -> bool:
	var material: Material = ResourceLoader.load(
		MASTER_MATERIAL_PATH
	) as Material

	if material == null:
		push_error(
			"Asset Tools: Could not load master material: " +
			MASTER_MATERIAL_PATH
		)
		return false

	_apply_master_material_recursive(
		root,
		material
	)

	return true


func _apply_master_material_recursive(
	node: Node,
	material: Material
) -> void:
	if node is MeshInstance3D:
		var mesh_instance: MeshInstance3D = (
			node as MeshInstance3D
		)

		mesh_instance.material_override = material

	for child: Node in node.get_children():
		_apply_master_material_recursive(
			child,
			material
		)


# ===================================================================
# COMPONENTS
# ===================================================================

func _add_component(
	root: Node,
	script_path: String,
	node_name: String
) -> bool:
	var component_script: Script = ResourceLoader.load(
		script_path
	) as Script

	if component_script == null:
		push_error(
			"Asset Tools: Could not load component script: " +
			script_path
		)
		return false

	var component: Node = Node.new()

	component.name = node_name
	component.set_script(component_script)

	root.add_child(component)
	component.owner = root

	return true


# ===================================================================
# COLLISION
# ===================================================================

func _add_convex_collision(
	root: RigidBody3D
) -> bool:
	var mesh_instance: MeshInstance3D = (
		_find_first_mesh(root)
	)

	if mesh_instance == null:
		push_error(
			"Asset Tools: No MeshInstance3D found for collision."
		)
		return false

	if mesh_instance.mesh == null:
		push_error(
			"Asset Tools: MeshInstance3D has no mesh."
		)
		return false

	var shape: ConvexPolygonShape3D = (
		mesh_instance.mesh.create_convex_shape(
			true,
			false
		)
	)

	if shape == null:
		push_error(
			"Asset Tools: Failed to generate convex collision."
		)
		return false

	var collision: CollisionShape3D = (
		CollisionShape3D.new()
	)

	collision.name = "CollisionShape3D"
	collision.shape = shape

	# Match the imported mesh transform relative to the rigid root.
	collision.transform = (
		root.global_transform.affine_inverse() *
		mesh_instance.global_transform
	)

	root.add_child(collision)
	collision.owner = root

	return true


func _find_first_mesh(
	node: Node
) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D

	for child: Node in node.get_children():
		var found: MeshInstance3D = (
			_find_first_mesh(child)
		)

		if found != null:
			return found

	return null


# ===================================================================
# SAVE
# ===================================================================

func _save_scene(
	root: Node,
	scene_path: String
) -> bool:
	var packed_scene: PackedScene = PackedScene.new()

	var pack_error: Error = packed_scene.pack(
		root
	)

	if pack_error != OK:
		push_error(
			"Asset Tools: Failed to pack scene: " +
			scene_path
		)
		return false

	var save_error: Error = ResourceSaver.save(
		packed_scene,
		scene_path
	)

	if save_error != OK:
		push_error(
			"Asset Tools: Failed to save scene: " +
			scene_path
		)
		return false

	return true


func _refresh_filesystem() -> void:
	var filesystem: EditorFileSystem = (
		EditorInterface.get_resource_filesystem()
	)

	filesystem.scan()


# ===================================================================
# CONTEXT MENU
# ===================================================================

class AssetToolsContextMenu:
	extends EditorContextMenuPlugin


	var editor_plugin: EditorPlugin


	func _popup_menu(
		paths: PackedStringArray
	) -> void:
		if paths.size() != 1:
			return

		var path: String = paths[0]

		if not path.ends_with(".blend"):
			return

		var submenu: PopupMenu = PopupMenu.new()

		submenu.add_item(
			"Prepare Scene",
			MENU_PREPARE_SCENE
		)

		submenu.add_item(
			"Prepare Interactable",
			MENU_PREPARE_INTERACTABLE
		)

		submenu.add_separator()

		submenu.add_item(
			"Prepare Rigid Interactable",
			MENU_PREPARE_RIGID_INTERACTABLE
		)

		submenu.id_pressed.connect(
			_on_submenu_pressed.bind(path)
		)

		add_context_submenu_item(
			"Asset Tools",
			submenu
		)


	func _on_submenu_pressed(
		id: int,
		path: String
	) -> void:
		match id:
			MENU_PREPARE_SCENE:
				editor_plugin.prepare_scene(
					path,
					false
				)

			MENU_PREPARE_INTERACTABLE:
				editor_plugin.prepare_scene(
					path,
					true
				)

			MENU_PREPARE_RIGID_INTERACTABLE:
				editor_plugin.prepare_rigid_interactable(
					path
				)
