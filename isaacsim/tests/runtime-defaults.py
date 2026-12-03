"""Check packaged Python startup defaults without starting Kit or a GPU."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


# A minimal SDK boundary lets the real packaged interpreter load its startup
# hook while recording the arguments that would reach Kit. Real Kit startup
# and rendering are checked separately by the manual GPU verification.
_SIMULATION_APP = """
import sys

class SimulationApp:
    def __init__(self, launch_config=None, experience=""):
        self.config = dict(launch_config or {})
        self.config.setdefault("experience", experience)
        self._start_app()

    def _start_app(self):
        self.kit_argv = list(sys.argv)
"""

_PROBE = """
import importlib
import json
import os
from pathlib import Path
import sys

sys.argv = json.loads(os.environ["PROBE_ARGV"])
original = sys.argv
before = list(sys.argv)
module = importlib.import_module(os.environ["PROBE_MODULE"])
config = json.loads(os.environ["PROBE_CONFIG"])
app = module.SimulationApp(config)
Path(os.environ["PROBE_OUTPUT"]).write_text(json.dumps({
    "argv": app.kit_argv,
    "config": app.config,
    "restored_argv": sys.argv == before and sys.argv is original,
}))
"""

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("package", type=Path)
args = parser.parse_args()
passed = []
with tempfile.TemporaryDirectory(prefix="isaac-runtime-defaults-") as temporary:
    root = Path(temporary)
    fixture = root / "fixture"
    for module in (fixture / "isaacsim/simulation_app", fixture / "simulation_app"):
        module.mkdir(parents=True)
        (module / "__init__.py").touch()
        (module / "simulation_app.py").write_text(_SIMULATION_APP)
    (fixture / "isaacsim/__init__.py").touch()

    def check(name, *, argv=(), config=None, overrides=None, root_path=None, extension_path=None,
              auto_root=True, auto_extension=True, gpu_flag=False, legacy=False, home_fallback=False):
        case = root / name
        home, data = case / "home", case / "data"
        home.mkdir(parents=True)
        output = case / "result.json"
        environment = dict(os.environ)
        for key in ("ISAACLAB_PORTABLE_ROOT", "ISAACSIM_PORTABLE_ROOT", "ISAACSIM_EXTSCACHE", "XDG_DATA_HOME"):
            environment.pop(key, None)
        environment.update({
            "HOME": str(home), "XDG_DATA_HOME": str(data),
            "PYTHONPATH": str(fixture), "PYTHONDONTWRITEBYTECODE": "1",
            "PROBE_ARGV": json.dumps(["consumer.py", *argv]),
            "PROBE_CONFIG": json.dumps(config or {}), "PROBE_OUTPUT": str(output),
            "PROBE_MODULE": "simulation_app.simulation_app" if legacy else "isaacsim.simulation_app.simulation_app",
        })
        environment.update(overrides or {})
        if home_fallback:
            environment.pop("XDG_DATA_HOME")
        completed = subprocess.run([args.package / "bin/isaacsim-python", "-c", _PROBE],
                                   cwd=fixture, env=environment, capture_output=True, text=True, timeout=60)
        assert completed.returncode == 0, (completed.stdout, completed.stderr)
        result = json.loads(output.read_text())
        assert result["restored_argv"], result
        expected = ["consumer.py", *argv]
        if auto_root:
            expected_root = root_path or (home / ".local/share/isaacsim" if home_fallback else data / "isaacsim")
            expected.extend(["--portable-root", str(expected_root)])
            assert expected_root.is_dir(), expected_root
        else:
            assert not (data / "isaacsim").exists(), result
        if auto_extension:
            expected_extension = extension_path or data / "isaacsim/extscache"
            expected.extend(["--ext-folder", str(expected_extension)])
            assert expected_extension.is_dir(), expected_extension
        if gpu_flag:
            expected.append("--/renderer/multiGpu/enabled=false")
        assert result["argv"] == expected, result
        for key, value in (config or {}).items():
            assert result["config"][key] == value, result
        passed.append(name)

    check("xdg-default")
    check("home-default", home_fallback=True, auto_extension=False,
          argv=("--ext-folder", str(root / "explicit-extensions")))
    check("sim-root-override", root_path=root / "sim-override",
          overrides={"ISAACSIM_PORTABLE_ROOT": str(root / "sim-override")})
    check("lab-root-override", root_path=root / "lab-override",
          overrides={"ISAACLAB_PORTABLE_ROOT": str(root / "lab-override")})
    check("extension-override", extension_path=root / "extension-override",
          overrides={"ISAACSIM_EXTSCACHE": str(root / "extension-override")})
    check("explicit-cli", auto_root=False, auto_extension=False,
          argv=("--portable-root", str(root / "explicit"), "--ext-folder", str(root / "explicit-ext")))
    check("explicit-equals", auto_root=False, auto_extension=False,
          argv=(f"--portable-root={root / 'equals'}", f"--ext-folder={root / 'equals-ext'}"))
    check("explicit-config", auto_root=False, auto_extension=False,
          config={"extra_args": ["--portable-root", str(root / "config"), "--ext-folder", str(root / "config-ext")]})
    check("legacy-import", legacy=True)
    check("lab-gpu-default", config={"experience": "isaaclab.python.kit"}, gpu_flag=True)
    check("lab-explicit-gpu", config={"experience": "isaaclab.python.kit", "multi_gpu": True})
    check("lab-cli-gpu", config={"experience": "isaaclab.python.kit"},
          argv=("--/renderer/multiGpu/enabled=true",))

print(json.dumps({"status": "passed", "cases": passed}, indent=2))
