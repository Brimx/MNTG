"""Pruebas del lanzador y editor sin conexión al compositor."""
from pathlib import Path
import subprocess
import tempfile


if __name__ == "__main__":
    base = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "out"; out.mkdir()
        env = dict(HOME=tmp, XDG_RUNTIME_DIR=tmp, PATH="/usr/bin", LANG="C.UTF-8",
                   QT_QPA_PLATFORM="offscreen", QT_SCALE_FACTOR="1", QT_QUICK_BACKEND="software",
                   MNTG_FONTS=str(base.parent / "assets" / "fonts"))
        for suite in ("tst_launcher.qml", "tst_pins.qml"):
            subprocess.run(["/usr/lib/qt6/bin/qmltestrunner", "-input", str(base / suite)],
                           cwd=out, env=env, timeout=15, check=True)
