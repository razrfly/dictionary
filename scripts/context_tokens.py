#!/usr/bin/env python3
"""Exact installed-GGUF vocabulary checks and bounded request token counts.
No model loading, inference, credentials or provider-payload files.
"""
import argparse, hashlib, json, pathlib, sys
from importlib.metadata import version
from tokenizers import Tokenizer, AddedToken
from jinja2.sandbox import SandboxedEnvironment
from jinja2 import StrictUndefined

def digest(data):
    return hashlib.sha256(data).hexdigest()

def file_hash(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

def build(args):
    from gguf import GGUFReader
    root, out = pathlib.Path(args.ollama_root), pathlib.Path(args.assets)
    out.mkdir(parents=True, exist_ok=True)
    hf = json.loads(pathlib.Path(args.tokenizer).read_text())
    tokenizer = Tokenizer.from_file(args.tokenizer)
    # GGUF QWEN35 uses byte BPE directly. HF's optional NFC normalizer is
    # not part of that GGUF path; preserve decomposed Unicode exactly.
    if hf["model"]["type"] != "BPE" or hf["pre_tokenizer"]["type"] != "Sequence":
        raise ValueError("unsupported tokenizer")
    expected_split = r"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?[\p{L}\p{M}]+|\p{N}| ?[^\s\p{L}\p{M}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"
    split, byte = hf["pre_tokenizer"]["pretokenizers"]
    if split != {"type":"Split","pattern":{"Regex":expected_split},"behavior":"Isolated","invert":False} or byte != {"type":"ByteLevel","add_prefix_space":False,"trim_offsets":False,"use_regex":False}:
        raise ValueError("unsupported split rules")
    tokenizer.normalizer = None
    models = {}
    for tag in ["9b", "4b"]:
        manifest_path = root / "manifests/registry.ollama.ai/library/qwen3.5" / tag
        manifest_bytes = manifest_path.read_bytes()
        manifest = json.loads(manifest_bytes)
        layer = next(x for x in manifest["layers"] if x["mediaType"].endswith(".model"))
        weight = root / "blobs" / layer["digest"].replace(":", "-")
        if file_hash(weight) != layer["digest"].split(":")[1]:
            raise ValueError("artifact hash mismatch")
        gguf = GGUFReader(str(weight))
        pre = gguf.fields["tokenizer.ggml.pre"].contents()
        if pre != "qwen35":
            raise ValueError("unsupported GGUF preprocessing")
        tokens = gguf.fields["tokenizer.ggml.tokens"].contents()
        vocab = tokenizer.get_vocab()
        missing = [t for i, t in enumerate(tokens) if t not in vocab]
        if missing:
            if not all(t.startswith("[PAD") for t in missing):
                raise ValueError("unexpected vocabulary difference")
            tokenizer.add_special_tokens([AddedToken(t, normalized=False, special=True) for t in missing])
        vocab = tokenizer.get_vocab()
        if len(vocab) != len(tokens) or set(vocab) != set(tokens):
            raise ValueError("vocabulary set mismatch")
        if any(vocab.get(t) != i for i,t in enumerate(tokens)):
            raise ValueError("token id mismatch")
        gm = gguf.fields["tokenizer.ggml.merges"].contents()
        hm = hf["model"]["merges"]
        hm = [" ".join(x) if isinstance(x,list) else x for x in hm]
        if gm != hm:
            raise ValueError("merge mismatch")
        template = gguf.fields["tokenizer.chat_template"].contents()
        template_file = tag + ".jinja"
        (out/template_file).write_text(template)
        models["qwen3.5:"+tag] = {
            "manifest_sha256": digest(manifest_bytes), "weights_sha256": layer["digest"].split(":")[1],
            "weights_bytes": weight.stat().st_size, "pretokenizer": pre, "normalizer": None, "vocab_count": len(tokens),
            "vocab_sha256": digest(json.dumps(tokens, ensure_ascii=False).encode()),
            "merges_sha256": digest(json.dumps(gm, ensure_ascii=False).encode()),
            "template_file": template_file, "native_template_sha256": digest(template.encode()),
            "runtime_template_sha256": "b507b9c2f6ca642bffcd06665ea7c91f235fd32daeefdf875a0f938db05fb315",
            "runtime_template": "{{ .Prompt }}", "runtime_version": "0.34.4"
        }
    tokenizer.save(str(out/"aligned-tokenizer.json"))
    manifest = {"version":"installed-qwen35-token-count-v1", "models":models,
        "tokenizer_sha256": file_hash(out/"aligned-tokenizer.json"),
        "upstream_tokenizer_sha256": file_hash(args.tokenizer),
        "packages": {p:version(p) for p in ["tokenizers","gguf","Jinja2"]}}
    (out/"manifest.json").write_text(json.dumps(manifest, indent=2))
    print(json.dumps(manifest))

def measure(args):
    assets = pathlib.Path(args.assets)
    manifest = json.loads((assets/"manifest.json").read_text())
    if any(version(p)!=v for p,v in manifest["packages"].items()):
        raise ValueError("tokenizer package changed")
    if file_hash(assets/"aligned-tokenizer.json") != manifest["tokenizer_sha256"]:
        raise ValueError("tokenizer changed")
    tokenizer = Tokenizer.from_file(str(assets/"aligned-tokenizer.json"))
    data = json.loads(sys.stdin.readline())
    results = []
    for request in data["requests"]:
        body = request["body"]
        pin = manifest["models"][body["model"]]
        selected_tokenizer_sha256 = manifest["tokenizer_sha256"]
        request_tokenizer = tokenizer
        if "tokenizer_file" in pin:
            selected_tokenizer_sha256 = pin["tokenizer_sha256"]
            tokenizer_path = assets / pin["tokenizer_file"]
            if file_hash(tokenizer_path) != selected_tokenizer_sha256:
                raise ValueError("model tokenizer changed")
            request_tokenizer = Tokenizer.from_file(str(tokenizer_path))
        for field in ["manifest_sha256","weights_sha256","runtime_version","runtime_template_sha256"]:
            if request["pin"][field] != pin[field]:
                raise ValueError("configuration pin mismatch")
        template = (assets/pin["template_file"]).read_text()
        if digest(template.encode()) != pin["native_template_sha256"]:
            raise ValueError("template changed")
        env = SandboxedEnvironment(undefined=StrictUndefined)
        def fail(message):
            raise ValueError("unsupported template input")
        env.globals["raise_exception"] = fail
        native = env.from_string(template).render(messages=body["messages"],
            add_generation_prompt=True, enable_thinking=body.get("think",False),
            tools=None, available_tools=None, documents=None, add_vision_id=False, bos_token=None, eos_token="<|im_end|>")
        messages = body["messages"]
        if [m["role"] for m in messages] != ["system", "user"] or body.get("tools"):
            raise ValueError("unsupported message topology")
        # Ollama v0.34.4 model/renderers/qwen35.go, text-only no-tool branch.
        renderer = pin.get("renderer", "qwen35")
        if renderer == "granite41":
            if pin["runtime_template_sha256"] != "89a0ab46e638b17149f5a596060e815cb019117e9c7f745aa8861a02d63d66ef" or body.get("think") not in [None, False]:
                raise ValueError("unsupported Granite template or thinking")
            # Exact no-tools system/user projection of the pinned official
            # Go template. Preserve content whitespace; Granite adds no BOS.
            expected = "".join("<|start_of_role|>"+m["role"]+"<|end_of_role|>"+m["content"]+"<|end_of_text|>\n" for m in messages)
            expected += "<|start_of_role|>assistant<|end_of_role|>"
        elif renderer == "phi4mini-boundary-v1":
            # Proposed, separately authorized local template correction. The
            # cached registry template omits the no-tools system end marker.
            # This exact projection matches Microsoft's documented format;
            # artifact/tokenizer alignment must still pass before inference.
            if pin["runtime_template_sha256"] != "1e8a63e92330684ba547df688fb7a80c6443a9a636309d948c7673441dcfd72d" or body.get("think") not in [None, False]:
                raise ValueError("unsupported Phi template or thinking")
            expected = "".join("<|"+m["role"]+"|>"+m["content"]+"<|end|>" for m in messages)
            expected += "<|assistant|>"
        elif renderer == "qwen35":
            expected = "".join("<|im_start|>"+m["role"]+"\n"+m["content"].strip()+"<|im_end|>\n" for m in messages)
            expected += "<|im_start|>assistant\n" + ("<think>\n" if body.get("think",False) else "<think>\n\n</think>\n\n")
        else:
            raise ValueError("unsupported native renderer")
        if native != expected:
            raise ValueError("native renderer mismatch")
        wire = request["serialized"]
        if json.loads(wire) != body:
            raise ValueError("wire request mismatch")
        native_tokens = len(request_tokenizer.encode(native, add_special_tokens=False).ids)
        wire_tokens = len(request_tokenizer.encode(wire, add_special_tokens=False).ids)
        ctx, reserve = body["options"]["num_ctx"], body["options"]["num_predict"]
        if not (isinstance(ctx,int) and ctx>0 and isinstance(reserve,int) and reserve>0):
            raise ValueError("unbounded generation")
        charged = max(native_tokens, wire_tokens)
        results.append({"model":body["model"],"native_prompt_tokens":native_tokens,
            "complete_request_tokens":wire_tokens,"reserved_output_tokens":reserve,"context_limit":ctx,
            "conservative_input_tokens":charged,"fits":charged+reserve<=ctx,
            "wire_sha256":digest(wire.encode()),"native_prompt_sha256":digest(native.encode()),
            "tokenizer_sha256":selected_tokenizer_sha256,"artifact":pin["weights_sha256"],
            "template_sha256":pin["native_template_sha256"]})
    print(json.dumps({"version":manifest["version"],"all_fit":all(x["fits"] for x in results),"models":results}))

p=argparse.ArgumentParser()
p.add_argument("action", choices=["build","measure"])
p.add_argument("--assets", required=True)
p.add_argument("--ollama-root")
p.add_argument("--tokenizer")
a=p.parse_args()
try:
    build(a) if a.action=="build" else measure(a)
except Exception as error:
    print(json.dumps({"error":"context_measurement_failed","error_type":type(error).__name__}))
    sys.exit(1)
