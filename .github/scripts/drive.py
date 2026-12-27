"""drive.py <device id> <command that writes a screenshot to a path>

Runs the device test and photographs the device each time the test asks.
"""
import base64, pathlib, shutil, socket, subprocess, sys, tempfile, textwrap, threading

device, *camera = sys.argv[1:]
shots = pathlib.Path("shots")
shots.mkdir(exist_ok=True)


def take(name):
    subprocess.run([*camera, str(shots / f"{name}.png")], stdin=subprocess.DEVNULL)


def listen(server):
    while True:
        caller, _ = server.accept()
        with caller:
            name = caller.makefile().readline().strip()
            if name.startswith("error "):
                print(base64.b64decode(name[6:]).decode(), flush=True)
            elif name.isalpha():
                take(name)


server = socket.create_server(("", 0))
threading.Thread(target=listen, args=(server,), daemon=True).start()
port = str(server.getsockname()[1])
if device.startswith("emulator-"):
    # Through adb, because the emulator cuts every connection when it switches networks.
    subprocess.run(["adb", "-s", device, "reverse", f"tcp:{port}", f"tcp:{port}"], check=True)
result = subprocess.run([
    "flutter", "drive", "-d", device,
    "--driver=test_driver/integration_test.dart", "--target=integration_test/app_test.dart",
    f"--dart-define=SHOTS=127.0.0.1:{port}",
]).returncode
if result:
    take("failed")

# A small copy of each picture in the log, for readers who can't download files.
for png in sorted(shots.glob("*.png"), key=lambda p: p.stat().st_mtime):
    jpg = pathlib.Path(tempfile.mkdtemp()) / "small.jpg"
    if shutil.which("sips"):
        subprocess.run(["sips", "-Z", "1100", "-s", "format", "jpeg", "-s", "formatOptions", "70", png, "--out", jpg], stdout=subprocess.DEVNULL)
    else:
        subprocess.run(["convert", png, "-resize", "1100x1100", "-quality", "70", jpg])
    if jpg.exists():
        text = "\n".join(textwrap.wrap(base64.b64encode(jpg.read_bytes()).decode(), 4000))
        print(f"::group::picture {png.stem}\n{text}\n::endgroup::", flush=True)
sys.exit(result)
