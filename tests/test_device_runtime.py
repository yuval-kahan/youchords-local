import subprocess
import sys
import unittest

from device_runtime import (
    build_utf8_subprocess_env,
    inspect_torch_cuda,
    resolve_compute_device,
    resolve_python_executable,
)


class FakeCuda:
    def __init__(self, available=True, name="Test NVIDIA GPU"):
        self.available = available
        self.name = name

    def is_available(self):
        return self.available

    def get_device_name(self, index):
        return self.name


class FakeTorch:
    def __init__(self, cuda):
        self.cuda = cuda


class DeviceRuntimeTests(unittest.TestCase):
    def test_auto_prefers_cuda_when_available(self):
        self.assertEqual(resolve_compute_device("auto", True), "cuda")

    def test_auto_falls_back_to_cpu_without_cuda(self):
        self.assertEqual(resolve_compute_device("auto", False), "cpu")

    def test_explicit_cuda_also_falls_back_to_cpu_without_cuda(self):
        self.assertEqual(resolve_compute_device("cuda", False), "cpu")

    def test_explicit_cpu_stays_on_cpu_when_cuda_exists(self):
        self.assertEqual(resolve_compute_device("cpu", True), "cpu")

    def test_inspection_reports_gpu_name(self):
        status = inspect_torch_cuda(FakeTorch(FakeCuda()))
        self.assertTrue(status["available"])
        self.assertEqual(status["name"], "Test NVIDIA GPU")

    def test_inspection_handles_cuda_runtime_errors(self):
        class BrokenCuda:
            def is_available(self):
                raise RuntimeError("no driver")

        status = inspect_torch_cuda(FakeTorch(BrokenCuda()))
        self.assertFalse(status["available"])
        self.assertIn("no driver", status["error"])

    def test_python_executable_defaults_to_current_venv_interpreter(self):
        self.assertEqual(
            resolve_python_executable(None, r"C:\YouChords\venv\Scripts\python.exe"),
            r"C:\YouChords\venv\Scripts\python.exe",
        )
        self.assertEqual(
            resolve_python_executable("   ", r"C:\YouChords\venv\Scripts\python.exe"),
            r"C:\YouChords\venv\Scripts\python.exe",
        )
        self.assertEqual(resolve_python_executable(None), sys.executable)

    def test_python_executable_respects_explicit_override(self):
        self.assertEqual(
            resolve_python_executable("/custom/bin/python", "/venv/bin/python"),
            "/custom/bin/python",
        )

    def test_utf8_subprocess_env_enforces_utf8_without_mutating_input(self):
        original = {"PATH": "/usr/bin", "PYTHONIOENCODING": "cp1252"}
        updated = build_utf8_subprocess_env(original)
        self.assertEqual(updated["PYTHONIOENCODING"], "utf-8")
        self.assertEqual(updated["PYTHONUTF8"], "1")
        self.assertEqual(updated["PATH"], "/usr/bin")
        self.assertEqual(original["PYTHONIOENCODING"], "cp1252")

    def test_utf8_subprocess_handles_unicode_emojis(self):
        proc = subprocess.run(
            [sys.executable, "-c", "print('\\U0001f504 ok')"],
            env=build_utf8_subprocess_env(),
            capture_output=True,
            check=True,
        )
        self.assertEqual(proc.stdout.decode("utf-8").strip(), "\U0001f504 ok")


if __name__ == "__main__":
    unittest.main()
