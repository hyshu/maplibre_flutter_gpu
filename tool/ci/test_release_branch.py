import unittest

from check_release_branch import allowed


class ReleaseBranchTest(unittest.TestCase):
    def test_only_globe_can_prepare_dev_releases(self):
        for ref in ("refs/heads/main", "refs/heads/feat/globe", "refs/heads/other", "refs/tags/main"):
            for stage in ("artifacts", "prepare"):
                with self.subTest(ref=ref, stage=stage):
                    self.assertEqual(allowed(ref, stage, b"0.5.0"), ref == "refs/heads/main")
                    for version in (b"0.5.0-dev.1", b"0.5.0-dev.12"):
                        self.assertEqual(allowed(ref, stage, version), ref == "refs/heads/feat/globe")
                    for version in (b"0.5.0-dev.0", b"0.5.0-dev.01", b"0.6.0-dev.1", b"0.5.0-rc.1"):
                        self.assertFalse(allowed(ref, stage, version))

    def test_globe_can_build_before_the_first_version_bump(self):
        ref = "refs/heads/feat/globe"
        self.assertTrue(allowed(ref, "artifacts", b"0.4.1"))
        self.assertFalse(allowed(ref, "prepare", b"0.4.1"))
