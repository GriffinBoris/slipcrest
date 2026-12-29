"""Bake single-surface shadow casters in the local frame of each moving part.
Run Blender 5 in background with --factory-startup -P tools/vehicle_shadows.py.
"""
from pathlib import Path
import bpy
import bmesh
from mathutils import Matrix

ROOT = Path(__file__).resolve().parents[1] / "assets/rides"
# Keep the actual tyres for the shadow pass. They flex at each contact.
# Include only opaque rigid parts, including each limb of the moving rider.
KITS = {
    "pilot": None,
    "mx450": "MxPower Bodywork Steering Clamp Sliders Arm Monoshock MXspokes",
    "heavy": "UTV Truck QuadLamps",
    "motorsport": "Utility BeadHub Rail RailWheel Twin TwinBars RailCarrier TwinCarrier Cluster",
    "hardware": "AtvKit TwinKit RailKit TurboKit TruckKit",
    "equipment": "ATVHardware ATVPack",
    "running_gear": None,
    "quad": "body fittings handlebar_mesh handlebar_fittings",
}


def shadow(part):
    mesh = part.data
    part.parent = None
    part.matrix_world = Matrix.Identity(4)
    mesh.materials.clear()
    # Discard UV, paint and split normals before welding the material seams.
    clean = bmesh.new()
    clean.from_mesh(mesh)
    bmesh.ops.remove_doubles(clean, verts=list(clean.verts), dist=.00004)
    target = bpy.data.meshes.new("Depth_" + part.name)
    # Rebuild the triangle list alone to avoid inheriting colour layers,
    # stale material slots and degenerate triangles from the source bevels.
    clean.verts.index_update()
    target.from_pydata([v.co for v in clean.verts], [], [
        tuple(v.index for v in f.verts) for f in clean.faces if f.calc_area() > 1e-12])
    clean.free()
    target.validate()
    target.update()
    target.shade_smooth()
    part.data = target
    triangles = len(target.polygons)
    # Use a higher ratio on fine controls, spokes, rails and narrow limbs.
    fraction = .06 if part.name == "MxPower" else .15 if triangles > 20000 else .25
    decimate = part.modifiers.new("Silhouette", 'DECIMATE')
    decimate.ratio = min(1., max(fraction, 220 / triangles))
    decimate.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = part
    bpy.ops.object.modifier_apply(modifier=decimate.name)
    target.validate()
    target.update()
    print(f"{part.name:22} {triangles:7} -> {len(target.polygons):6}")


bpy.ops.wm.read_factory_settings(use_empty=True)
for kit, names in KITS.items():
    bpy.ops.object.select_all(action='DESELECT')
    bpy.ops.import_scene.gltf(filepath=str(ROOT / f"{kit}.glb"))
    selected = set(bpy.context.selected_objects)
    keep = {obj for obj in selected if obj.type == 'MESH' and
            (names is None or obj.name in names.split())}
    if names is not None:
        assert {obj.name for obj in keep} == set(names.split()), kit
    for obj in sorted(keep, key=lambda part: part.name):
        shadow(obj)
    for obj in selected - keep:
        bpy.data.objects.remove(obj, do_unlink=True)

bpy.ops.export_scene.gltf(
    filepath=str(ROOT / "shadows.glb"), export_format="GLB", export_yup=True,
    export_texcoords=False, export_tangents=False, export_animations=False,
    export_vertex_color="NONE", export_materials="NONE",
)
