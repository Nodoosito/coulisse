"""Add Swift files to the Xcode project with the same target membership as a
reference file already in it. Coulisse adds its sources this way (the project
lists every file by hand).

Usage:
  python3 -I scripts/pbx_add.py "Hidden Bar.xcodeproj/project.pbxproj" <group> <sibling group> <file> <reference file> [<file> <reference> ...]

<group> is created next to <sibling group> when it does not exist (its path is
the group name); an existing group is reused. A file already listed is skipped.
"""
import hashlib
import re
import sys

proj, group_name, sibling = sys.argv[1], sys.argv[2], sys.argv[3]
pairs = list(zip(sys.argv[4::2], sys.argv[5::2]))
s = open(proj).read()


def uid(seed):
    return hashlib.md5(seed.encode()).hexdigest()[:24].upper()


gm = re.search(r'(\w{24}) /\* %s \*/ = \{\s*isa = PBXGroup;' % re.escape(group_name), s)
if gm:
    gid = gm.group(1)
else:
    gid = uid('group' + group_name)
    sib = re.search(r'(\w{24}) /\* %s \*/,' % re.escape(sibling), s)
    assert sib, 'sibling group not found'
    s = s[:sib.end()] + f'\n\t\t\t\t{gid} /* {group_name} */,' + s[sib.end():]
    block = (f'\t\t{gid} /* {group_name} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t);\n'
             f'\t\t\tpath = {group_name};\n\t\t\tsourceTree = "<group>";\n\t\t}};\n')
    s = s.replace('/* End PBXGroup section */', block + '/* End PBXGroup section */', 1)

for name, ref in pairs:
    if f'path = {name};' in s:
        print('already there:', name)
        continue
    fid = uid('file' + name)
    s = s.replace('/* End PBXFileReference section */',
                  f'\t\t{fid} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; '
                  f'path = {name}; sourceTree = "<group>"; }};\n/* End PBXFileReference section */', 1)
    gm = re.search(r'%s /\* %s \*/ = \{\s*isa = PBXGroup;\s*children = \(' % (gid, re.escape(group_name)), s)
    s = s[:gm.end()] + f'\n\t\t\t\t{fid} /* {name} */,' + s[gm.end():]
    # One build file per Sources phase that lists the reference, placed right after
    # it. The phase lines go in from the end of the file backwards, then the build
    # file definitions, which sit earlier in the file, so no offset goes stale.
    ref_lines = list(re.finditer(r'\n(\t+)(\w{24}) /\* %s in Sources \*/,' % re.escape(ref), s))
    assert ref_lines, f'reference {ref} is in no Sources phase'
    build_ids = [uid(f'build{name}{index}') for index in range(len(ref_lines))]
    for match, bid in sorted(zip(ref_lines, build_ids), key=lambda pair: -pair[0].start()):
        s = s[:match.end()] + f'\n{match.group(1)}{bid} /* {name} in Sources */,' + s[match.end():]
    definitions = ''.join(f'\t\t{bid} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {name} */; }};\n'
                          for bid in build_ids)
    s = s.replace('/* End PBXBuildFile section */', definitions + '/* End PBXBuildFile section */', 1)
    print('added', name, 'to', len(ref_lines), 'targets')

open(proj, 'w').write(s)
