"""A small copy of each picture in the log, for readers who can't download files."""
import base64, pathlib, shutil, subprocess, tempfile, textwrap


def show(folder):
    for png in sorted(pathlib.Path(folder).glob("*.png"), key=lambda p: p.stat().st_mtime):
        jpg = pathlib.Path(tempfile.mkdtemp()) / "small.jpg"
        if shutil.which("sips"):
            subprocess.run(["sips", "-Z", "1100", "-s", "format", "jpeg", "-s", "formatOptions", "70", png, "--out", jpg], stdout=subprocess.DEVNULL)
        else:
            subprocess.run(["convert", png, "-resize", "1100x1100", "-quality", "70", jpg])
        if jpg.exists():
            text = "\n".join(textwrap.wrap(base64.b64encode(jpg.read_bytes()).decode(), 4000))
            print(f"::group::picture {png.stem}\n{text}\n::endgroup::", flush=True)
