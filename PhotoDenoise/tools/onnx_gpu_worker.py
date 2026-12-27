#!/usr/bin/env python3
import sys
import os
import gc
import struct
import numpy as np

os.environ.setdefault("ORT_LOGGING_LEVEL", "3")
import glob as _glob
_venv_root = os.path.dirname(os.path.dirname(os.path.abspath(sys.executable)))
_nv_dirs = _glob.glob(os.path.join(_venv_root, "lib", "python*", "site-packages", "nvidia", "*", "lib"))
if _nv_dirs:
    os.environ["LD_LIBRARY_PATH"] = ":".join(_nv_dirs) + (":" + os.environ["LD_LIBRARY_PATH"] if os.environ.get("LD_LIBRARY_PATH") else "")
import onnxruntime as ort
try:
    if hasattr(ort, "preload_dlls"):
        ort.preload_dlls()
except Exception:
    pass


def read_exact(stream, n):
    buf = bytearray()
    while len(buf) < n:
        chunk = stream.read(n - len(buf))
        if not chunk:
            break
        buf.extend(chunk)
    return bytes(buf)


def run_safe(sess, inp_name, out_name, arr):
    b = arr.shape[0]
    try:
        return sess.run([out_name], {inp_name: arr})[0].astype(np.float32)
    except Exception:
        gc.collect()
        if b <= 1:
            raise
        step = max(1, b // 4)
        chunks = []
        for i in range(0, b, step):
            sub = np.ascontiguousarray(arr[i:i + step])
            chunks.append(run_safe(sess, inp_name, out_name, sub))
        return np.concatenate(chunks, axis=0)


def main():
    sess = None
    cur_model = ""
    inp_name = "input"
    out_name = "output"

    while True:
        hdr = sys.stdin.buffer.read(4)
        if not hdr or len(hdr) < 4:
            break
        cmd = struct.unpack("<I", hdr)[0]
        if cmd == 0:
            sess = None
            gc.collect()
            break
        elif cmd == 1:
            plen = struct.unpack("<I", sys.stdin.buffer.read(4))[0]
            mpath = sys.stdin.buffer.read(plen).decode("utf-8")
            if mpath != cur_model or sess is None:
                sess = None
                gc.collect()
                so = ort.SessionOptions()
                so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
                so.enable_mem_pattern = False
                cuda_opts = {
                    "arena_extend_strategy": "kSameAsRequested",
                    "cudnn_conv_algo_search": "HEURISTIC",
                }
                providers = [("CUDAExecutionProvider", cuda_opts), "CPUExecutionProvider"]
                sess = ort.InferenceSession(mpath, sess_options=so, providers=providers)
                cur_model = mpath
                inp_name = sess.get_inputs()[0].name
                out_name = sess.get_outputs()[0].name
                active = sess.get_providers()[0]
                sys.stderr.write(f"[ONNX-GPU-Worker] Loaded '{os.path.basename(mpath)}' on {active}\n")
                sys.stderr.flush()
            ok = 1 if "CUDA" in sess.get_providers()[0] else 0
            sys.stdout.buffer.write(struct.pack("<I", ok))
            sys.stdout.buffer.flush()
        elif cmd == 2:
            b, c, h, w = struct.unpack("<IIII", sys.stdin.buffer.read(16))
            nbytes = b * c * h * w * 4
            raw = read_exact(sys.stdin.buffer, nbytes)
            arr = np.frombuffer(raw, dtype=np.float32).reshape((b, c, h, w))
            out = run_safe(sess, inp_name, out_name, arr)
            sys.stdout.buffer.write(out.tobytes())
            sys.stdout.buffer.flush()


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, EOFError):
        pass
