"""Правит .import: 3D-текстуры -> VRAM-сжатие + мипы, карты нормалей -> normal_map, петли -> loop, glTF -> без лишних узлов. Запускать после первого импорта."""
import os,re,sys
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); n=0
def put(t,k,v):
    r=re.compile(r'^'+re.escape(k)+r'=.*$',re.M); return r.sub(f'{k}={v}',t) if r.search(t) else t.replace('[params]\n',f'[params]\n\n{k}={v}\n',1)
for d,_,fs in os.walk(R):
    if '.godot' in d: continue
    for f in fs:
        if not f.endswith('.import'): continue
        p=os.path.join(d,f); rel=os.path.relpath(p,R); t=o=open(p).read(); b=f[:-7]
        if 'importer="texture"' in t and rel.startswith('assets'):
            nor=bool(re.search(r'(_nor|_normal|_n)\.(jpg|png)$',b)); t=put(t,'compress/mode','2'); t=put(t,'compress/high_quality','false'); t=put(t,'mipmaps/generate','true'); t=put(t,'compress/normal_map','1' if nor else '2'); t=put(t,'detect_3d/compress_to','0'); t=put(t,'roughness/mode','1')
            if re.search(r'(atlas|hair|impostor)',b): t=put(t,'process/fix_alpha_border','true')
            small='/props/' in rel and not re.search(r'props/(hatchet|machete|sledgehammer|tent_|rock_moss|dead_tree)',rel) or re.search(r'(_arm|_orm)\.(jpg|png)$',b)
            t=put(t,'process/size_limit','512' if small else '0')
        if 'importer="oggvorbisstr"' in t: t=put(t,'loop','true' if '/loop/' in rel or '/music/' in rel and 'credits' not in rel else 'false')
        if 'importer="scene"' in t: t=put(t,'meshes/generate_lods','true' if '/props/' in rel or '/vehicles/' in rel else 'false'); t=put(t,'meshes/create_shadow_meshes','true'); t=put(t,'meshes/light_baking','0'); t=put(t,'animation/import','false')
        if t!=o: open(p,'w').write(t); n+=1
print('changed',n)
