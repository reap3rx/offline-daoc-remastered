"""Read the hand-made hair out of the .blend: every visible curve in the given collections (not a bevel profile)
as its finished mesh (shape, bevel, taper as built), its middle line, its control points and their place along it,
and its free_joints. Blender metres -> the game's figure space (inches, same axes). Run on a copy:
  blender -b <copy.blend> --python curves_out.py -- <out.json> <race> <collection> [<collection> ...]"""
import bpy, json, sys
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
out_path, race, cols = argv[0], argv[1], argv[2:]
K = 1 / 0.0254
PATH_RES, PROF_RES = 4, 2
# each race's place in the row of mannequins: its collection's "hd_offset" (heads_build.py, 2026-12-17)
_rc = bpy.data.collections.get(race)
OFFSET = Vector((float(_rc["hd_offset"]), 0, 0)) if _rc is not None and "hd_offset" in _rc.keys() else \
    {"cel_f": Vector((0, 0, 0)), "elf_f": Vector((0.6, 0, 0))}[race]
dg = bpy.context.evaluated_depsgraph_get()
bevels = {ob.data.bevel_object.name for ob in bpy.data.objects if ob.type == 'CURVE' and ob.data.bevel_object}


def g(v):
    v = v - OFFSET
    return [v.x * K, v.y * K, v.z * K]


targets = []
for cn in cols:
    col = bpy.data.collections.get(cn)
    if col is None:
        print("no collection", cn); continue
    for ob in col.all_objects:
        if ob.type != 'CURVE' or ob.name in bevels or ob.hide_get() or ob.hide_viewport:
            continue
        targets.append((cn, ob))

def mesh_of(ob):
    ev = ob.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev)
    return me

# (game resolution: the profile and the path coarser - the ridges kept, ~300 points a clump, not ~12000)
for cn, ob in targets:
    ob.data.resolution_u = int(PATH_RES)
    if ob.data.bevel_object is not None:
        ob.data.bevel_object.data.resolution_u = int(PROF_RES)
dg.update()
# pass 1: the finished meshes
meshes = {}
for cn, ob in targets:
    meshes[ob.name] = mesh_of(ob)
# pass 2: the middle lines - the same curves without their bevel
for cn, ob in targets:
    ob.data.bevel_mode = 'ROUND'; ob.data.bevel_object = None; ob.data.bevel_depth = 0.0; ob.data.extrude = 0.0
dg.update()
res = []
for cn, ob in targets:
    mw = ob.matrix_world
    me = meshes[ob.name]
    me.calc_loop_triangles()
    V = [g(mw @ v.co) for v in me.vertices]
    N = [list((mw.to_3x3() @ v.normal).normalized()) for v in me.vertices]
    F = [list(t.vertices) for t in me.loop_triangles]
    UV = None
    if me.uv_layers:
        uvl = me.uv_layers[0].data
        UV = [[0.0, 0.0] for _ in me.vertices]
        for lp in me.loops:
            UV[lp.vertex_index] = list(uvl[lp.index].uv)
    cm = mesh_of(ob)
    C = [g(mw @ v.co) for v in cm.vertices]
    sp = ob.data.splines[0]
    pts = list(sp.points) if sp.type in ('NURBS', 'POLY') else list(sp.bezier_points)
    CP = [g(mw @ Vector(tuple(p.co)[:3])) for p in pts]
    RAD = [p.radius for p in pts]
    res.append(dict(name=ob.name, collection=cn, verts=V, normals=N, tris=F, uv=UV, centre=C, ctrl=CP, radii=RAD,
                    free_joints=ob.get("free_joints"), material=(ob.active_material.name if ob.active_material else None), order=getattr(sp, 'order_u', None),
                    endpoint=getattr(sp, 'use_endpoint_u', None)))
    print(ob.name, len(V), "verts", len(F), "tris", len(C), "centre", len(CP), "ctrl", "uv", UV is not None, "free", ob.get("free_joints"), "mat", ob.active_material.name if ob.active_material else None)
json.dump(dict(race=race, curves=res), open(out_path, "w"))
print("wrote", len(res))
