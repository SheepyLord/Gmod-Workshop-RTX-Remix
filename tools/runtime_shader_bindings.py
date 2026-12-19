"""Check that every managed shader of a built runtime tree binds what its C++ pipeline layout declares.

The runtime declares each compute and ray generation pass's descriptors in C++ (`BEGIN_PARAMETER()` ...
`END_PARAMETER()` in a `ManagedShader` class) and builds the pipeline layout from that list; the shader's SPIR-V
declares its own bindings. Vulkan requires a shader resource's descriptor type to match the layout's
(VUID-VkComputePipelineCreateInfo-layout-07990) and every resource the shader declares to be in the layout (-07988).
NVIDIA's driver accepts a mismatch; AMD's refuses the pipeline, and the pass then never runs (GitHub issue 45, ADR
0428: the RCAS pass's combined `Sampler2D` against a `TEXTURE2D` and a `SAMPLER` left Radeon cards a grey picture).

Usage: python -I tools/runtime_shader_bindings.py --tree <runtime source tree> [--build _CompRelease_x64]
Exit: 0 every declaration matches its shader; 1 a mismatch (listed); 2 no shader declarations or compiled shaders.
"""
from __future__ import annotations

import argparse
import ast
import operator
import re
import struct
import sys
from dataclasses import dataclass
from pathlib import Path

# SPIR-V opcodes, decorations and storage classes the check reads.
OP_NAME, OP_DECORATE, OP_VARIABLE, OP_TYPE_POINTER = 5, 71, 59, 32
OP_TYPE_IMAGE, OP_TYPE_SAMPLER, OP_TYPE_SAMPLED_IMAGE = 25, 26, 27
OP_TYPE_ARRAY, OP_TYPE_RUNTIME_ARRAY, OP_TYPE_STRUCT = 28, 29, 30
OP_TYPE_ACCELERATION_STRUCTURE = 5341
DECORATION_BINDING, DECORATION_SET, DECORATION_BUFFER_BLOCK = 33, 34, 3
STORAGE_BUFFER_CLASS = 12
DIM_BUFFER = 5

# Ray tracing hit, miss and intersection shaders take the layout of the pipeline's ray generation pass, so only a
# differing type is reported for them, not a binding their own (often empty) list leaves out.
HIT_GROUP = re.compile(r'(closestHit|anyHit|miss|intersection)', re.I)
DEFINE = re.compile(r'^\s*#\s*define\s+([A-Za-z_]\w*)(\([^)]*\))?\s+(.*?)\s*$')
CALL = re.compile(r'([A-Za-z_]\w*)\s*(\(([^()]*(?:\([^()]*\)[^()]*)*)\))?')


@dataclass(frozen=True)
class Binding:
    set: int
    binding: int
    kind: str
    name: str


@dataclass(frozen=True)
class Declaration:
    code: str
    shader_class: str
    source: Path
    slots: tuple  # ((binding or None, descriptor type, macro text), ...)


def spirv_bindings(data: bytes) -> list[Binding]:
    """The descriptor bindings a SPIR-V module declares, with their Vulkan descriptor types."""
    if len(data) < 20 or len(data) % 4:
        raise ValueError('not a SPIR-V module')
    words = struct.unpack(f'<{len(data) // 4}I', data)
    if words[0] != 0x07230203:
        raise ValueError('not a SPIR-V module')
    types, pointers, variables, decorations, names = {}, {}, {}, {}, {}
    i = 5
    while i < len(words):
        count, op = words[i] >> 16, words[i] & 0xFFFF
        if count == 0:
            raise ValueError('a SPIR-V instruction of length 0')
        ops = words[i + 1:i + count]
        if op == OP_DECORATE and len(ops) >= 2:
            decorations.setdefault(ops[0], {})[ops[1]] = ops[2] if len(ops) > 2 else True
        elif op == OP_NAME and ops:
            raw = struct.pack(f'<{len(ops) - 1}I', *ops[1:])
            names[ops[0]] = raw.split(b'\0', 1)[0].decode('utf-8', 'replace')
        elif op == OP_TYPE_POINTER:
            pointers[ops[0]] = (ops[1], ops[2])
        elif op == OP_VARIABLE:
            variables[ops[1]] = (ops[0], ops[2])
        elif op in (OP_TYPE_IMAGE, OP_TYPE_SAMPLER, OP_TYPE_SAMPLED_IMAGE, OP_TYPE_ARRAY, OP_TYPE_RUNTIME_ARRAY,
                    OP_TYPE_STRUCT, OP_TYPE_ACCELERATION_STRUCTURE):
            types[ops[0]] = (op, ops[1:])
        i += count

    def kind(type_id: int, storage: int, depth: int = 0) -> str:
        op, rest = types.get(type_id, (None, ()))
        if op in (OP_TYPE_ARRAY, OP_TYPE_RUNTIME_ARRAY) and depth < 8:
            return kind(rest[0], storage, depth + 1)
        if op == OP_TYPE_SAMPLER:
            return 'SAMPLER'
        if op == OP_TYPE_SAMPLED_IMAGE:
            return 'COMBINED_IMAGE_SAMPLER'
        if op == OP_TYPE_IMAGE:
            dim, sampled = rest[1], rest[5]
            if dim == DIM_BUFFER:
                return 'UNIFORM_TEXEL_BUFFER' if sampled == 1 else 'STORAGE_TEXEL_BUFFER'
            return 'SAMPLED_IMAGE' if sampled == 1 else 'STORAGE_IMAGE'
        if op == OP_TYPE_ACCELERATION_STRUCTURE:
            return 'ACCELERATION_STRUCTURE'
        if op == OP_TYPE_STRUCT:
            if storage == STORAGE_BUFFER_CLASS or DECORATION_BUFFER_BLOCK in decorations.get(type_id, {}):
                return 'STORAGE_BUFFER'
            return 'UNIFORM_BUFFER'
        return f'unknown(op {op})'

    found = []
    for variable, (pointer, storage) in variables.items():
        decoration = decorations.get(variable, {})
        if DECORATION_BINDING not in decoration:
            continue
        _, pointee = pointers.get(pointer, (None, None))
        found.append(Binding(decoration.get(DECORATION_SET, 0), decoration[DECORATION_BINDING], kind(pointee, storage),
                             names.get(variable, '')))
    return sorted(found, key=lambda b: (b.set, b.binding))


def strip_comments(text: str) -> str:
    text = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S)
    return re.sub(r'//[^\n]*', ' ', text)


def read(path: Path) -> str:
    return path.read_text(encoding='utf-8', errors='replace')


def macro_types(manager_header: Path) -> dict[str, str]:
    """The binding macros of rtx_shader_manager.h: TEXTURE2D -> SAMPLED_IMAGE, SAMPLER2D -> COMBINED_IMAGE_SAMPLER, ..."""
    types = {}
    for line in read(manager_header).split('\n'):
        m = re.match(r'\s*#\s*define\s+(\w+)\(binding\)\s+\{\s*binding,\s*VK_DESCRIPTOR_TYPE_(\w+)', line)
        if m:
            types[m.group(1)] = m.group(2).removesuffix('_KHR')
    return types


def collect_defines(src: Path) -> dict[str, str]:
    """Object-like #defines of the runtime's headers (binding numbers and binding lists)."""
    defines: dict[str, str] = {}
    for pattern in ('*.h', '*.slangh', '*.hlsli', '*.inl'):
        for path in sorted(src.rglob(pattern)):
            lines = strip_comments(read(path)).split('\n')
            i = 0
            while i < len(lines):
                line = lines[i]
                while line.rstrip().endswith('\\') and i + 1 < len(lines):
                    i += 1
                    line = line.rstrip()[:-1] + ' ' + lines[i]
                m = DEFINE.match(line)
                if m and not m.group(2):
                    defines.setdefault(m.group(1), m.group(3))
                i += 1
    return defines


OPERATORS = {ast.Add: operator.add, ast.Sub: operator.sub, ast.Mult: operator.mul, ast.Div: operator.floordiv,
             ast.FloorDiv: operator.floordiv, ast.LShift: operator.lshift, ast.RShift: operator.rshift,
             ast.BitOr: operator.or_, ast.BitAnd: operator.and_}


def evaluate(expression: str, defines: dict[str, str], depth: int = 0) -> int:
    """An integer binding expression: numbers, #defined names and + - * / << >> | & ( )."""
    if depth > 24:
        raise ValueError(f'the definition of {expression!r} does not end')
    text = re.sub(r'\b(0[xX][0-9a-fA-F]+|\d+)[uUlL]*\b', r'\1', expression.strip())
    try:
        tree = ast.parse(text, mode='eval')
    except SyntaxError as error:
        raise ValueError(f'{expression!r} is not an integer expression') from error

    def value(node):
        if isinstance(node, ast.Expression):
            return value(node.body)
        if isinstance(node, ast.Constant) and isinstance(node.value, int):
            return node.value
        if isinstance(node, ast.Name):
            if node.id not in defines:
                raise ValueError(f'{node.id} is not defined')
            return evaluate(defines[node.id], defines, depth + 1)
        if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub):
            return -value(node.operand)
        if isinstance(node, ast.BinOp) and type(node.op) in OPERATORS:
            return OPERATORS[type(node.op)](value(node.left), value(node.right))
        raise ValueError(f'{expression!r} is not an integer expression')

    return value(tree)


def slots_of(block: str, types: dict[str, str], defines: dict[str, str], depth: int = 0) -> list:
    slots = []
    for m in CALL.finditer(block):
        word, args = m.group(1), m.group(3)
        if word in types and args is not None:
            try:
                slots.append((evaluate(args, defines), types[word], f'{word}({args.strip()})'))
            except ValueError:
                slots.append((None, types[word], f'{word}({args.strip()})'))
        elif depth < 6 and word in defines and any(f'{t}(' in defines[word] for t in types):
            slots += slots_of(defines[word], types, defines, depth + 1)
    return slots


def tables(folders: list[Path]) -> dict[str, tuple[str, str]]:
    """One-parameter macros the build generates to list a pass's variants: name -> (parameter, body), as in
    gbuffer_variants.h's `#define RTX_SHADER_VARIANT_MATRIX_..._RGEN(X) X(0, 0, 2, 0, 0, gbuffer_rayquery_raygen) ...`."""
    found = {}
    for folder in folders:
        if not folder.is_dir():
            continue
        for path in sorted(folder.glob('*.h')):
            text = strip_comments(read(path))
            for m in re.finditer(r'^[ \t]*#[ \t]*define[ \t]+(\w+)\((\w+)\)((?:[^\n]*\\\n)*[^\n]*)', text, re.M):
                found[m.group(1)] = (m.group(2), m.group(3))
    return found


def declarations(src: Path, types: dict[str, str], defines: dict[str, str],
                 generated: dict[str, tuple[str, str]] | None = None) -> list[Declaration]:
    """Every ManagedShader's descriptor list, under the compiled shader names it is used with."""
    generated = generated or {}
    classes, found = {}, []
    # rtx_shader_manager.h defines the macros themselves (SHADER_SOURCE(className, stage, code), ...).
    sources = sorted(path for path in list(src.rglob('*.cpp')) + list(src.rglob('*.h'))
                     if path.name != 'rtx_shader_manager.h')
    for path in sources:
        text = strip_comments(read(path))
        if 'BEGIN_PARAMETER' not in text:
            continue
        for cls in re.finditer(r'class\s+(\w+)\s*:\s*public\s+ManagedShader\s*\{', text):
            end = text.find('END_PARAMETER', cls.end())
            if end < 0:
                continue
            body = text[cls.end():end]
            block = re.search(r'BEGIN_PARAMETER\(\)(.*)$', body, re.S)
            if not block:
                continue
            slots = tuple(slots_of(block.group(1), types, defines))
            classes[cls.group(1)] = (slots, path)
            source = re.search(r'SHADER_SOURCE\(\s*(\w+)\s*,[^,]+,\s*(\w+)\s*\)', body)
            if source:
                found.append(Declaration(source.group(2), cls.group(1), path, slots))
    variant = re.compile(r'GET_SHADER_VARIANT\(\s*[^,()]+,\s*(\w+)\s*,\s*(\w+)\s*\)')
    macro = re.compile(r'^[ \t]*#[ \t]*define[ \t]+(\w+)\(([^)]*)\)((?:[^\n]*\\\n)*[^\n]*)', re.M)
    for path in sources:
        text = strip_comments(read(path))
        # A file's own macros that wrap GET_SHADER_VARIANT (the G-buffer pass's GBUFFER_..._CASE(..., code)): each
        # use names a compiled shader by the macro's parameter.
        for m in macro.finditer(text):
            params = [p.strip() for p in m.group(2).split(',')]
            inner = variant.search(m.group(3))
            if not inner or inner.group(1) not in classes or inner.group(2) not in params:
                continue
            index = params.index(inner.group(2))
            slots, where = classes[inner.group(1)]
            uses = [use.group(1) for use in re.finditer(rf'\b{m.group(1)}\(([^()]*)\)', text[m.end():])]
            # ... or handed to a generated variant table, which calls it once for each variant.
            for table in re.finditer(rf'\b(\w+)\(\s*{m.group(1)}\s*\)', text[m.end():]):
                if table.group(1) in generated:
                    parameter, body = generated[table.group(1)]
                    uses += [call.group(1) for call in re.finditer(rf'\b{parameter}\(([^()]*)\)', body)]
            for use in uses:
                args = [a.strip() for a in use.split(',')]
                if len(args) == len(params) and re.fullmatch(r'\w+', args[index]):
                    found.append(Declaration(args[index], inner.group(1), where, slots))
        for m in variant.finditer(macro.sub('', text)):
            if m.group(1) in classes:
                slots, where = classes[m.group(1)]
                found.append(Declaration(m.group(2), m.group(1), where, slots))
    return found


def check(tree: Path, build: str = '_CompRelease_x64') -> tuple[list[str], int, list[str]]:
    """(mismatches, declarations checked, compiled shader names that were missing)."""
    src = tree / 'src'
    spv_dir = tree / build / 'src' / 'dxvk' / 'rtx_shaders'
    types = macro_types(src / 'dxvk' / 'rtx_render' / 'rtx_shader_manager.h')
    defines = collect_defines(src)
    generated = tables([spv_dir])
    problems, checked, missing = [], 0, []
    seen = set()
    for declaration in declarations(src / 'dxvk', types, defines, generated):
        key = (declaration.code, declaration.shader_class)
        if key in seen:
            continue
        seen.add(key)
        spv = spv_dir / f'{declaration.code}.spv'
        if not spv.exists():
            missing.append(declaration.code)
            continue
        checked += 1
        layout = {}
        for binding, kind, macro in declaration.slots:
            if binding is not None:
                layout.setdefault(binding, (kind, macro))
        unresolved = [macro for binding, _, macro in declaration.slots if binding is None]
        where = f'{declaration.code} ({declaration.shader_class}, {declaration.source.name})'
        for bound in spirv_bindings(spv.read_bytes()):
            if bound.set != 0:
                continue  # the bindless sets are the runtime's own global layout
            if bound.binding not in layout:
                if not HIT_GROUP.search(declaration.code):
                    note = f' (bindings not read: {", ".join(unresolved)})' if unresolved else ''
                    problems.append(f'{where}: the shader binds {bound.kind} {bound.name} at {bound.binding}, '
                                    f'which the layout leaves out{note}')
            elif layout[bound.binding][0] != bound.kind:
                kind, macro = layout[bound.binding]
                problems.append(f'{where}: binding {bound.binding} is {kind} in the layout ({macro}) and '
                                f'{bound.kind} in the shader ({bound.name})')
    return problems, checked, missing


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--tree', type=Path, required=True, help='the runtime source tree that was built')
    parser.add_argument('--build', default='_CompRelease_x64', help='its build folder (default _CompRelease_x64)')
    args = parser.parse_args(argv)
    manager = args.tree / 'src' / 'dxvk' / 'rtx_render' / 'rtx_shader_manager.h'
    if not manager.is_file():
        print(f'runtime_shader_bindings: no {manager}', file=sys.stderr)
        return 2
    problems, checked, missing = check(args.tree, args.build)
    if checked == 0:
        print('runtime_shader_bindings: no compiled shader matched a declaration (is the tree built?)', file=sys.stderr)
        return 2
    for line in problems:
        print('MISMATCH', line)
    print(f'runtime_shader_bindings: {checked} shader declarations checked, {len(problems)} mismatches'
          + (f'; {len(missing)} without a compiled shader' if missing else ''))
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
