#!/usr/bin/env python3
# Repository lint for the chezmoi source tree. Stdlib only.
#
#   python3 tools/check.py                 run every repo check
#   python3 tools/check.py commit-msg FILE validate a commit message
import ast
import fnmatch
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = 'home'

BASH_SHEBANGS = ('#!/bin/bash', '#! /bin/bash', '#!/usr/bin/env bash')
PY_SHEBANG = '#!/usr/bin/env python3'
COMMIT_TYPES = ('feat', 'fix', 'refactor', 'docs', 'chore')
COMMIT_RE = re.compile(
    r'^(%s)(\([a-z0-9._-]+\))?: [^A-Z]+$' % '|'.join(COMMIT_TYPES))
AI_TRAILER_RE = re.compile(r'^\s*co-authored-by:.*(claude|anthropic)', re.I)
# Template functions that need secrets or external state to render.
SECRET_FUNCS_RE = re.compile(r'\b(pass|passFields|gopass|decrypt|output)\b')
SHELL_PAREN_FUNC_RE = re.compile(r'^\s*[A-Za-z_][\w-]*\s*\(\)')
HOME_BIN_RE = re.compile(r'(?:~|\$HOME|\$\{HOME\})/bin/([\w./-]+)')
# Import name -> requirements.txt distribution name.
DIST_NAMES = {
    'dateutil': 'python-dateutil',
    'todoist_api_python': 'todoist-api-python',
}
# Prefixes chezmoi strips from each source path component.
ATTR_PREFIXES = ('after_', 'before_', 'create_', 'empty_', 'encrypted_',
                 'exact_', 'executable_', 'literal_', 'modify_', 'once_',
                 'onchange_', 'private_', 'readonly_', 'remove_', 'run_',
                 'symlink_')
FONT_ACTIONS = ('increase_font_size', 'decrease_font_size', 'reset_font_size')


def tracked_files(root):
    # Include untracked, non-ignored files so new files lint before `git add`.
    out = subprocess.run(['git', 'ls-files', '-z', '--cached', '--others',
                          '--exclude-standard'], cwd=root,
                         capture_output=True, text=True, check=True).stdout
    return [p for p in dict.fromkeys(out.split('\0')) if p and os.path.isfile(
        os.path.join(root, p))]


def read(root, path):
    with open(os.path.join(root, path), encoding='utf-8',
              errors='replace') as f:
        return f.read()


def target_name(source_path):
    """Map a chezmoi source path to its target path (relative to ~)."""
    parts = []
    for comp in source_path.split('/'):
        changed = True
        while changed:
            changed = False
            for prefix in ATTR_PREFIXES:
                if comp.startswith(prefix):
                    comp = comp[len(prefix):]
                    changed = True
        if comp.startswith('dot_'):
            comp = '.' + comp[4:]
        for suffix in ('.tmpl', '.literal', '.asc', '.age'):
            if comp.endswith(suffix):
                comp = comp[:-len(suffix)]
        parts.append(comp)
    return '/'.join(parts)


def source_targets(files):
    targets = set()
    for path in files:
        if not path.startswith(SOURCE + '/'):
            continue
        rel = path[len(SOURCE) + 1:]
        if rel.startswith('.chezmoi'):
            continue
        targets.add(target_name(rel))
    return targets


def check_shell(root, files):
    errors = []
    for path in files:
        if not path.endswith('.sh'):
            continue
        text = read(root, path)
        first = text.split('\n', 1)[0].strip()
        base = os.path.basename(path)
        if base.startswith('executable_') and first not in BASH_SHEBANGS:
            errors.append('%s:1: executable shell script needs a bash '
                          'shebang' % path)
        in_source = path.startswith(SOURCE + '/')
        if (in_source and first in BASH_SHEBANGS
                and not base.startswith('executable_')):
            errors.append('%s: has a shebang but no executable_ prefix; '
                          'sourced libraries should drop the shebang' % path)
        for n, line in enumerate(text.splitlines(), 1):
            if SHELL_PAREN_FUNC_RE.match(line):
                errors.append('%s:%d: define functions with the '
                              '`function name() {` keyword form' % (path, n))
        result = subprocess.run(['bash', '-n', os.path.join(root, path)],
                                capture_output=True, text=True)
        if result.returncode:
            errors.append('%s: bash -n: %s' % (path, result.stderr.strip()))
    return errors


def local_modules(files):
    return {os.path.splitext(os.path.basename(p))[0].replace(
        'executable_', '') for p in files if p.endswith('.py')}


def requirements(root):
    path = os.path.join(root, 'requirements.txt')
    if not os.path.exists(path):
        return set()
    with open(path) as f:
        return {re.split(r'[<>=!~\[ ]', line.strip())[0].lower()
                for line in f if line.strip() and not line.startswith('#')}


def check_python(root, files):
    errors = []
    reqs = requirements(root)
    local = local_modules(files)
    used = set()
    for path in files:
        if not path.endswith('.py'):
            continue
        text = read(root, path)
        try:
            tree = ast.parse(text, path)
        except SyntaxError as e:
            errors.append('%s:%s: syntax error: %s' % (path, e.lineno, e.msg))
            continue
        if text.split('\n', 1)[0] != PY_SHEBANG:
            errors.append('%s:1: python scripts start with `%s`'
                          % (path, PY_SHEBANG))
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                if len(node.names) > 1:
                    errors.append('%s:%d: one import per line'
                                  % (path, node.lineno))
                mods = [a.name for a in node.names]
            elif isinstance(node, ast.ImportFrom) and node.level == 0:
                mods = [node.module]
            else:
                continue
            for mod in mods:
                top = mod.split('.')[0]
                if top in sys.stdlib_module_names or top in local:
                    continue
                dist = DIST_NAMES.get(top, top).lower()
                used.add(dist)
                if dist not in reqs:
                    errors.append('%s:%d: third-party import %r missing '
                                  'from requirements.txt as %r'
                                  % (path, node.lineno, top, dist))
    for dist in sorted(reqs - used):
        errors.append('requirements.txt: %r is not imported by any script'
                      % dist)
    return errors


def check_templates(root, files):
    errors = []
    for path in files:
        is_tmpl = path.endswith('.tmpl') or '/.chezmoitemplates/' in path
        if not path.startswith(SOURCE + '/') or not is_tmpl:
            continue
        text = read(root, path)
        if SECRET_FUNCS_RE.search(text):
            continue
        result = subprocess.run(
            ['chezmoi', '--source', os.path.join(root, SOURCE),
             'execute-template'], input=text, capture_output=True, text=True)
        if result.returncode:
            errors.append('%s: template does not render: %s'
                          % (path, result.stderr.strip().splitlines()[-1]))
    return errors


def ignore_patterns(root):
    path = os.path.join(root, SOURCE, '.chezmoiignore')
    if not os.path.exists(path):
        return []
    patterns = []
    for n, line in enumerate(read(root, path).splitlines(), 1):
        line = line.strip()
        if line and not line.startswith(('#', '{{')):
            patterns.append((n, line.lstrip('!')))
    return patterns


def check_ignore(root, files):
    targets = source_targets(files)
    errors = []
    for n, pattern in ignore_patterns(root):
        if '__pycache__' in pattern or '.py[' in pattern:
            continue
        hit = any(fnmatch.fnmatch(t, pattern) or t.startswith(pattern + '/')
                  for t in targets)
        if not hit:
            errors.append('%s/.chezmoiignore:%d: %r matches no source file'
                          % (SOURCE, n, pattern))
    return errors


def check_bin_refs(root, files):
    targets = source_targets(files)
    errors = []
    for path in files:
        if path.startswith('tools/'):
            continue
        for n, line in enumerate(read(root, path).splitlines(), 1):
            for ref in HOME_BIN_RE.findall(line):
                ref = ref.rstrip('.')
                if 'bin/' + ref not in targets and not any(
                        t.startswith('bin/' + ref + '/') for t in targets):
                    errors.append('%s:%d: ~/bin/%s is not managed by this '
                                  'repo' % (path, n, ref))
    return errors


def check_ghostty(root, files):
    path = SOURCE + '/dot_config/ghostty/config'
    if path not in files:
        return []
    binds = {}
    for line in read(root, path).splitlines():
        m = re.match(r'\s*keybind\s*=\s*(.+?)=(\w+)', line)
        if m and m.group(2) in FONT_ACTIONS:
            mods, _, key = m.group(1).rpartition('+')
            binds.setdefault(m.group(2), set()).add((mods, key))
    errors = []
    for action, combos in binds.items():
        for mods, key in combos:
            for a, b in (('ctrl', 'super'), ('super', 'ctrl')):
                if a in mods.split('+'):
                    twin = '+'.join(b if m == a else m
                                    for m in mods.split('+'))
                    if (twin, key) not in combos:
                        errors.append(
                            '%s: %s+%s=%s has no %s+%s twin (macOS keyboards '
                            'differ; bind both ctrl and super)'
                            % (path, mods, key, action, twin, key))
    return errors


def check_node_tests(root, files):
    import shutil
    tests = [p for p in files if p.endswith('.test.mjs')]
    if tests and not shutil.which('node'):
        print('note: node not found; skipped %d JS test file(s)' % len(tests),
              file=sys.stderr)
        return []
    errors = []
    for path in tests:
        result = subprocess.run(['node', '--test', os.path.basename(path)],
                                cwd=os.path.join(root, os.path.dirname(path)),
                                capture_output=True, text=True)
        if result.returncode:
            errors.append('%s: node --test failed:\n%s'
                          % (path, result.stdout[-2000:]))
    return errors


def check_commit_msg(text):
    lines = [l for l in text.splitlines() if not l.startswith('#')]
    subject = lines[0] if lines else ''
    errors = []
    if not COMMIT_RE.match(subject):
        errors.append('commit subject %r must match `type(scope): lowercase '
                      'description` with type in %s'
                      % (subject, ', '.join(COMMIT_TYPES)))
    for line in lines:
        if AI_TRAILER_RE.match(line):
            errors.append('remove AI co-author trailer: %r' % line)
    return errors


CHECKS = (check_shell, check_python, check_templates, check_ignore,
          check_bin_refs, check_ghostty, check_node_tests)


def run_all(root):
    files = tracked_files(root)
    errors = []
    for check in CHECKS:
        errors.extend(check(root, files))
    return errors


def main(argv):
    if len(argv) == 3 and argv[1] == 'commit-msg':
        with open(argv[2]) as f:
            errors = check_commit_msg(f.read())
    elif len(argv) == 1:
        errors = run_all(ROOT)
    else:
        print(__doc__ or 'usage: check.py [commit-msg FILE]', file=sys.stderr)
        return 2
    for e in errors:
        print(e, file=sys.stderr)
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
