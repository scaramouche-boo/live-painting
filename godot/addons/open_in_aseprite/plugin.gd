# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

@tool
extends EditorPlugin
## Double-click (or Enter) on an .aseprite / .ase file in the FileSystem dock opens it in Aseprite.
## Uses the program path already set for Aseprite Wizard in Editor Settings.

const COMMAND := "aseprite/general/command_path"
const REQUEST := "res://tools/live/open.txt"
const FALLBACK_AFTER := 10.0      # seconds; Aseprite needs a few to start


func _enter_tree() -> void:
	var dock := EditorInterface.get_file_system_dock()
	for tree: Tree in dock.find_children("*", "Tree", true, false):
		tree.item_activated.connect(_on_tree.bind(tree))
	for list: ItemList in dock.find_children("*", "ItemList", true, false):
		list.item_activated.connect(_on_list.bind(list))


func _exit_tree() -> void:
	var dock := EditorInterface.get_file_system_dock()
	for node in dock.find_children("*", "Tree", true, false) + dock.find_children("*", "ItemList", true, false):
		for link in node.get_signal_connection_list("item_activated"):
			if link.callable.get_object() == self: node.disconnect("item_activated", link.callable)


func _on_tree(tree: Tree) -> void:
	var item := tree.get_selected()
	if item: _open(item.get_metadata(0))


func _on_list(index: int, list: ItemList) -> void:
	_open(list.get_item_metadata(index))


func _open(path: Variant) -> void:
	if not path is String or not path.get_extension().to_lower() in ["aseprite", "ase"]: return
	var file := ProjectSettings.globalize_path(path)
	# The Live Painting extension watches for this file and opens what it names.
	DirAccess.make_dir_recursive_absolute(REQUEST.get_base_dir())
	var request := FileAccess.open(REQUEST + ".tmp", FileAccess.WRITE)
	if request:
		request.store_line(file)
		request.close()
		DirAccess.rename_absolute(REQUEST + ".tmp", REQUEST)
	_start([])
	await get_tree().create_timer(FALLBACK_AFTER).timeout
	if request and FileAccess.file_exists(REQUEST) and FileAccess.get_file_as_string(REQUEST).strip_edges() == file:
		DirAccess.remove_absolute(REQUEST)      # nobody took it: the extension is not installed
		_start([file])


func _start(files: Array) -> void:
	var settings := EditorInterface.get_editor_settings()
	var command: String = settings.get_setting(COMMAND) if settings.has_setting(COMMAND) else "aseprite"
	var error: int
	if OS.get_name() == "macOS" and ".app/" in command:
		# "open" reuses the Aseprite that is already running instead of starting another.
		error = OS.create_process("/usr/bin/open", ["-a", command.get_slice(".app/", 0) + ".app"] + files)
	elif files:
		error = OS.create_process(command, files)
	if error == -1: push_error("Could not start Aseprite. Check %s in Editor Settings." % COMMAND)
