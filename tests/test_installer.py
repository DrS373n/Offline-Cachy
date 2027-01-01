import importlib.machinery
import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]


def load(name, filename):
    loader = importlib.machinery.SourceFileLoader(name, str(ROOT / filename))
    spec = importlib.util.spec_from_loader(name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


installer = load("installer", "overlay/usr/local/bin/offline-cachy-install")
repo = load("repo", "tools/repo.py")


def part(name="/dev/sda2", fs="ext4", kind="0fc63daf-8483-4772-8e79-3d69d8477de4",
         size=50 * 1024 ** 3, mounted=None):
    return {"name": name, "fstype": fs, "parttype": kind, "size": size,
            "pkname": "/dev/sda", "mountpoints": mounted or []}


class InstallerTests(unittest.TestCase):
    def test_windows_partitions_and_live_mounts_are_not_install_targets(self):
        self.assertFalse(installer.is_root(part(kind="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7")))
        self.assertFalse(installer.is_root(part(kind="de94bba4-06d1-4d40-a16a-bfd50179d6ac")))
        self.assertFalse(installer.is_root(part(kind="e3c9e316-0b5c-4db8-817d-f92df00215ae")))
        self.assertFalse(installer.is_root(part(fs="ntfs")))
        self.assertFalse(installer.is_root(part(mounted=["/run/archiso"])))
        self.assertFalse(installer.is_root(part(size=39 * 1024 ** 3)))
        self.assertTrue(installer.is_root(part(fs="btrfs")))
        self.assertTrue(installer.is_root(part(fs="")))

    def test_esp_is_never_format_target(self):
        esp = part("/dev/sda1", "vfat", installer.ESP_TYPE, 512 * 1024 ** 2)
        self.assertTrue(installer.is_esp(esp))
        self.assertFalse(installer.is_root(esp))
        self.assertFalse(installer.is_esp({**esp, "fstype": "ntfs"}))
        self.assertFalse(installer.is_esp({**esp, "mountpoints": ["/boot"]}))

    def test_partition_menu_is_shown_once_even_when_target_is_not_first(self):
        esp = part("/dev/vda1", "vfat", installer.ESP_TYPE, 512 * 1024 ** 2)
        root = part("/dev/vda2")
        with patch.object(installer, "menu", return_value="/dev/vda2") as menu:
            self.assertIs(installer.select_partition([esp, root], installer.is_root, "root"), root)
        menu.assert_called_once()

    def test_existing_firmware_entry_must_match_partition_and_loader(self):
        entry = ("Boot0004* Windows Boot Manager\tHD(1,GPT,OTHER)/File(\\EFI\\Microsoft\\Boot\\bootmgfw.efi)\n"
                 "Boot0007* Offline CachyOS\tHD(2,GPT,ABCD-1234,0x800)/File(\\EFI\\OfflineCachy\\grubx64.efi)")
        with patch.object(installer, "output", side_effect=[entry, "ABCD-1234"]):
            self.assertEqual(installer.existing_entry("Offline CachyOS", "\\EFI\\OfflineCachy\\grubx64.efi",
                                                       "/dev/nvme0n1", "2"), "0007")
        with patch.object(installer, "output", side_effect=[entry, "DIFFERENT"]):
            with self.assertRaisesRegex(ValueError, "points elsewhere"):
                installer.existing_entry("Offline CachyOS", "\\EFI\\OfflineCachy\\grubx64.efi",
                                         "/dev/nvme0n1", "2")
        with patch.object(installer, "output", side_effect=[entry, "ABCD-1234"]):
            with self.assertRaisesRegex(ValueError, "another partition"):
                installer.existing_entry("Offline CachyOS", "\\EFI\\OfflineCachy\\grubx64.efi",
                                         "/dev/nvme0n1", "3")

    def test_boot_entry_creation_appends_to_existing_boot_order(self):
        with patch.object(installer, "existing_entry", side_effect=[None, "0008"]) as existing, \
                patch.object(installer, "output", return_value="BootOrder: 0001,0004"), \
                patch.object(installer, "run") as run:
            self.assertEqual(installer.add_efi("/dev/nvme0n1", "2"), "0008")
        self.assertEqual(existing.call_count, 2)
        self.assertEqual(run.call_args_list[0].args[0],
                         ["efibootmgr", "--create-only", "--disk", "/dev/nvme0n1",
                          "--part", "2", "--label", "Offline CachyOS", "--loader",
                          "\\EFI\\OfflineCachy\\grubx64.efi"])
        self.assertEqual(run.call_args_list[1].args[0],
                         ["efibootmgr", "--bootorder", "0001,0004,0008"])

    def test_existing_boot_order_is_not_modified_when_entry_present(self):
        self.assertEqual(installer.boot_order("BootCurrent: 0001\nBootOrder: 0001,0008"), ["0001", "0008"])
        self.assertEqual(installer.boot_order("BootOrder: "), [])
        with patch.object(installer, "existing_entry", return_value="0008"), \
                patch.object(installer, "output", return_value="BootOrder: 0001,0008"), \
                patch.object(installer, "run") as run:
            installer.add_efi("/dev/sda", "1")
        run.assert_not_called()

    def test_offline_config_has_no_remote_repositories(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "pacman.conf"
            installer.offline_config(path)
            text = path.read_text()
            self.assertIn("Server = file:///offline/repo", text)
            self.assertNotIn("https://", text)
            self.assertNotIn("Include", text)

    def test_formatting_requires_explicit_confirmation(self):
        with patch.object(installer, "ask", return_value=False):
            self.assertFalse(installer.format_root(part()))
        self.assertTrue(installer.format_root(part(fs="")))
        with patch.object(installer, "ask", return_value=True):
            self.assertTrue(installer.format_root(part()))

    def test_nonempty_root_is_refused_without_formatting(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            installer.require_empty(root)
            (root / "important").touch()
            with self.assertRaisesRegex(ValueError, "not empty"):
                installer.require_empty(root)


class RepositoryTests(unittest.TestCase):
    def test_snapshot_only_copies_the_resolved_packages(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            cache = root / "cache"
            destination = root / "repo"
            cache.mkdir()
            destination.mkdir()
            (cache / "one-1-any.pkg.tar.zst").write_bytes(b"one")
            (cache / "two-1-any.pkg.tar.zst").write_bytes(b"two")
            (destination / "old-1-any.pkg.tar.zst").write_bytes(b"old")
            urls = root / "urls"
            urls.write_text("https://example.org/repo/one-1-any.pkg.tar.zst\n")
            manifest = root / "manifest"
            repo.snapshot(cache, destination, urls, manifest)
            self.assertEqual(sorted(p.name for p in destination.iterdir()), ["one-1-any.pkg.tar.zst"])
            self.assertIn("one-1-any.pkg.tar.zst", manifest.read_text())

    def test_verify_rejects_missing_explicit_package(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "resolved"
            path.write_text("base\nlinux-cachyos\n")
            repo.verify(path, "base")
            with self.assertRaisesRegex(ValueError, "linux-cachyos-nvidia-open"):
                repo.verify(path, "linux-cachyos-nvidia-open")


if __name__ == "__main__":
    unittest.main()
