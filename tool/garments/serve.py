"""Runs the app's garment models on a computer, for read_test.dart.

    pip install ai-edge-litert numpy
    python serve.py [port]
"""
import hashlib, http.server, pathlib, sys, threading

import numpy as np
from ai_edge_litert.interpreter import Interpreter

MODELS = pathlib.Path(__file__).resolve().parents[2] / 'android/app/src/main/assets/garments'
loaded, known, one = {}, {}, threading.Lock()


def run(name, data):
    if name not in loaded:
        loaded[name] = Interpreter(str(MODELS / f'{name}.tflite'), num_threads=2)
        loaded[name].allocate_tensors()
    i = loaded[name]
    d = i.get_input_details()[0]
    i.set_tensor(d['index'], np.frombuffer(data, 'f').reshape(d['shape']))
    i.invoke()
    # GarmentModels.kt passes on the same outputs.
    out = [o for o in i.get_output_details() if name != 'pose' or o['name'] in ('Identity', 'Identity_1')]
    return b''.join(np.asarray(i.get_tensor(o['index']), 'f').tobytes() for o in sorted(out, key=lambda o: o['name']))


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def do_POST(self):
        data = self.rfile.read(int(self.headers['content-length']))
        key = self.path + hashlib.md5(data).hexdigest()
        with one:
            if key not in known:
                known[key] = run(self.path[1:], data)
        self.send_response(200)
        self.send_header('content-length', str(len(known[key])))
        self.end_headers()
        self.wfile.write(known[key])

    def log_message(self, *_):
        pass


http.server.ThreadingHTTPServer(('127.0.0.1', int((sys.argv + [8765])[1])), Handler).serve_forever()
