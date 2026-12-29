"""Prepare the two CC0 cliff scans for fitting to the Kestrel survey.

Run in a background Blender process after fetching the coastal sources.
The game ships only the fitted geometry and packed colour and normal maps.
"""

from pathlib import Path
import bpy
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "build/coast/basalt"


def reduce_cliff(name, faces):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(CACHE / name / (name + ".gltf")))
    (model,) = (item for item in bpy.context.scene.objects if item.type == "MESH")
    bpy.context.view_layer.objects.active = model
    print("Input", name, len(model.data.polygons), flush=True)
    collapse = model.modifiers.new("Fit rock", "DECIMATE")
    collapse.ratio = min(1, faces / len(model.data.polygons))
    collapse.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=collapse.name)
    mesh = model.data
    mesh.calc_loop_triangles()
    positions = np.empty((len(mesh.vertices), 3), "f")
    mesh.vertices.foreach_get("co", positions.ravel())
    corners = np.empty((len(mesh.loops), 1), "i")
    mesh.loops.foreach_get("vertex_index", corners.ravel())
    uv = np.empty((len(mesh.loops), 2), "f")
    mesh.uv_layers.active.data.foreach_get("uv", uv.ravel())
    uv[:, 1] = 1 - uv[:, 1]
    loops = np.empty((len(mesh.loop_triangles), 3), "i")
    mesh.loop_triangles.foreach_get("loops", loops.ravel())
    # Preserve UV seams. Blender's up axis becomes Y, and the Godot
    # clockwise order is the reverse of Blender's front winding.
    vertices, index = np.unique(np.column_stack((corners, uv)), axis=0, return_inverse=True)
    pos = positions[vertices[:, 0].astype("i")][:, (0, 2, 1)]
    pos[:, 2] *= -1
    index = index.reshape(-1)[loops[:, ::-1]]
    np.savez_compressed(CACHE / (name + ".npz"), xyz=pos, uv=vertices[:, 1:].astype("f"), index=index.astype("i"))
    print("Output", len(pos), len(index), pos.min(0), pos.max(0), flush=True)


reduce_cliff("coastal_cliff_01", 18000)
reduce_cliff("coastal_cliff_04", 24000)
