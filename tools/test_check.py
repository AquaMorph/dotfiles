#!/usr/bin/env python3
# Tests for tools/check.py: each rule must pass good input and flag bad input.
import atexit
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check  # noqa: E402


class Repo:
    """Temporary git repo with the files given as {path: text}."""

    def __init__(self, files):
        self.root = tempfile.mkdtemp()
        atexit.register(shutil.rmtree, self.root, True)
        subprocess.run(['git', 'init', '-q'], cwd=self.root, check=True)
        for path, text in files.items():
            full = os.path.join(self.root, path)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, 'w') as f:
                f.write(text)
        subprocess.run(['git', 'add', '-A'], cwd=self.root, check=True)

    def errors(self, *checks):
        files = check.tracked_files(self.root)
        out = []
        for c in checks:
            out.extend(c(self.root, files))
        return out


GOOD_SH = '#!/bin/bash\n# Demo\nfunction do_it() {\n  echo hi\n}\n'


class ShellTests(unittest.TestCase):
    def test_good_script(self):
        r = Repo({'home/bin/executable_a.sh': GOOD_SH,
                  'home/bin/lib.sh': '# Library\nfunction f() { :; }\n'})
        self.assertEqual(r.errors(check.check_shell), [])

    def test_missing_shebang(self):
        r = Repo({'home/bin/executable_a.sh': 'echo hi\n'})
        self.assertIn('bash shebang', r.errors(check.check_shell)[0])

    def test_shebang_without_executable_prefix(self):
        r = Repo({'home/bin/a.sh': GOOD_SH})
        self.assertIn('executable_', r.errors(check.check_shell)[0])

    def test_prefix_rule_only_in_source_tree(self):
        r = Repo({'tools/install.sh': GOOD_SH})
        self.assertEqual(r.errors(check.check_shell), [])

    def test_paren_function(self):
        r = Repo({'home/bin/executable_a.sh': '#!/bin/bash\nf() {\n  :\n}\n'})
        self.assertIn('function name()', r.errors(check.check_shell)[0])

    def test_syntax_error(self):
        r = Repo({'home/bin/executable_a.sh': '#!/bin/bash\nif true; then\n'})
        self.assertIn('bash -n', r.errors(check.check_shell)[0])


class PythonTests(unittest.TestCase):
    def test_good(self):
        r = Repo({'requirements.txt': 'requests\npython-dateutil\n',
                  'home/bin/a.py': '#!/usr/bin/env python3\nimport os\n'
                  'import requests\nfrom dateutil import tz\nimport b\n',
                  'home/bin/b.py': '#!/usr/bin/env python3\n'})
        self.assertEqual(r.errors(check.check_python), [])

    def test_multi_import_and_shebang(self):
        r = Repo({'home/bin/a.py': 'import os, sys\n'})
        errs = ' '.join(r.errors(check.check_python))
        self.assertIn('one import per line', errs)
        self.assertIn('#!/usr/bin/env python3', errs)

    def test_requirements_drift(self):
        r = Repo({'requirements.txt': 'unused\n',
                  'home/bin/a.py': '#!/usr/bin/env python3\nimport requests\n'})
        errs = ' '.join(r.errors(check.check_python))
        self.assertIn("'requests' missing", errs)
        self.assertIn("'unused' is not imported", errs)


class TargetTests(unittest.TestCase):
    def test_target_name(self):
        self.assertEqual(check.target_name('private_dot_ssh/encrypted_config.asc'),
                         '.ssh/config')
        self.assertEqual(check.target_name('bin/executable_x.sh'), 'bin/x.sh')
        self.assertEqual(check.target_name('dot_config/a/b.json.tmpl'),
                         '.config/a/b.json')

    def test_stale_ignore_entry(self):
        r = Repo({'home/.chezmoiignore': '{{ if true }}\nbin/a.sh\n'
                  'bin/gone.sh\n.config/x\n{{ end }}\n',
                  'home/bin/executable_a.sh': GOOD_SH,
                  'home/dot_config/x/y': ''})
        errs = r.errors(check.check_ignore)
        self.assertEqual(len(errs), 1)
        self.assertIn('bin/gone.sh', errs[0])

    def test_untracked_new_file_counts(self):
        r = Repo({'home/.chezmoiignore': 'bin/new.sh\n'})
        os.makedirs(os.path.join(r.root, 'home/bin'))
        with open(os.path.join(r.root, 'home/bin/executable_new.sh'), 'w') as f:
            f.write(GOOD_SH)
        self.assertEqual(r.errors(check.check_ignore), [])

    def test_stale_bin_reference(self):
        r = Repo({'home/bin/executable_a.sh': GOOD_SH,
                  'home/dot_zshrc': 'source ~/bin/a.sh\n$HOME/bin/old.sh\n'})
        errs = r.errors(check.check_bin_refs)
        self.assertEqual(len(errs), 1)
        self.assertIn('old.sh', errs[0])


class TemplateTests(unittest.TestCase):
    def test_render(self):
        r = Repo({'home/a.tmpl': '{{ .chezmoi.os }}\n',
                  'home/b.tmpl': '{{ if }}\n',
                  'home/c.tmpl': '{{ pass "x" }}\n'})
        errs = r.errors(check.check_templates)
        self.assertEqual(len(errs), 1)
        self.assertIn('home/b.tmpl', errs[0])


class GhosttyTests(unittest.TestCase):
    PATH = 'home/dot_config/ghostty/config'

    def test_twins(self):
        r = Repo({self.PATH: 'keybind = ctrl+==increase_font_size:1\n'
                  'keybind = super+==increase_font_size:1\n'})
        self.assertEqual(r.errors(check.check_ghostty), [])

    def test_missing_super(self):
        r = Repo({self.PATH: 'keybind = ctrl+-=decrease_font_size:1\n'})
        self.assertIn('super+-', r.errors(check.check_ghostty)[0])


class CommitTests(unittest.TestCase):
    def test_good(self):
        for msg in ('feat(zsh): update dotfiles', 'fix: x\n\nBody Text',
                    'chore(repo): ignore caches\n# Comment'):
            self.assertEqual(check.check_commit_msg(msg), [], msg)

    def test_bad(self):
        for msg in ('Update stuff', 'feat(zsh): Update dotfiles',
                    'refector(x): y', 'feat(x):y', ''):
            self.assertTrue(check.check_commit_msg(msg), msg)

    def test_ai_trailer(self):
        msg = 'fix: x\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n'
        self.assertIn('co-author', check.check_commit_msg(msg)[0])


class RepoTests(unittest.TestCase):
    def test_this_repo_is_clean(self):
        # Lint the working tree as it would be committed, untracked included.
        r = Repo({})
        subprocess.run(['git', 'clone', '-q', '--no-local', check.ROOT,
                        r.root + '/c'], check=True)
        subprocess.run(['rsync', '-a', '--delete', '--exclude', '.git', check.ROOT + '/',
                        r.root + '/c/'], check=True)
        subprocess.run(['git', 'add', '-A'], cwd=r.root + '/c', check=True)
        self.assertEqual(check.run_all(r.root + '/c'), [])


if __name__ == '__main__':
    unittest.main()
