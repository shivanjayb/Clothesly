"""Makes the models that find clothes in a photo on an Android phone.

    pip install torch open_clip_torch tensorflow-cpu ai-edge-quantizer
    python build.py                 # writes android/app/src/main/assets/garments

Three come from Google and are used as they are or with smaller numbers; the one
that names a piece is TinyCLIP's picture half, with the words of
lib/services/garment_kinds.dart already compared, so no text model ships. It
gives a mark for each kind, then one for each color.
Sources and licences are in SOURCES.md, which also goes into the app.
"""
import argparse, hashlib, pathlib, re, urllib.request, zipfile

import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
OUT = ROOT / 'android/app/src/main/assets/garments'
GOOGLE = 'https://storage.googleapis.com/mediapipe-models/'
FROM = {
    'touch.tflite': GOOGLE + 'interactive_segmenter/magic_touch/float32/1/magic_touch.tflite',
    'wear.tflite': GOOGLE + 'image_segmenter/selfie_multiclass_256x256/float32/1/selfie_multiclass_256x256.tflite',
    'pose.task': GOOGLE + 'pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task',
    'tinyclip.pt': 'https://github.com/wkcn/TinyCLIP-model-zoo/releases/download/checkpoints/'
                   'TinyCLIP-auto-ViT-22M-32-Text-10M-LAION400M.pt',
}
SHA = {  # so a changed file is noticed
    'touch.tflite': 'e24338a717c1b7ad8d159666677ef400babb7f33b8ad60c4d96db4ecf694cd25',
    'wear.tflite': 'c6748b1253a99067ef71f7e26ca71096cd449baefa8f101900ea23016507e0e0',
    'pose.task': '59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a',
    'tinyclip.pt': 'fadfe0486c7eb64208d2cfe4dec08120b284a37a11dc2c63cb5dfbac0ed4f018',
}
TEMPLATES = ['a photo of a {}.', 'a {} on a white background.', 'a product photo of a {}.',
             'a photo of a person wearing a {}.', 'a folded {}.']
# A color is compared as the color of any of these.
THINGS = ['shirt', 't-shirt', 'pair of pants', 'dress', 'jacket', 'pair of shoes', 'skirt', 'sweater', 'hat', 'piece of clothing']


def fetch(name, cache):
    f = cache / name
    if not f.exists():
        urllib.request.urlretrieve(FROM[name], f)
    got = hashlib.sha256(f.read_bytes()).hexdigest()
    assert SHA[name] == got, f'{name} is not the file this was made with'
    return f


def sentences():
    """What stands for each kind and then each color, in the order of the lists."""
    text = (ROOT / 'lib/services/garment_kinds.dart').read_text()
    kinds = re.findall(r"^  GarmentKind\('([^']*)', '([^']*)', '([^']*)', '([^']*)'\)", text, re.M)
    colours = re.findall(r"^  GarmentColour\('([^']*)', '([^']*)'", text, re.M)
    assert kinds and colours
    return [[t.format(k[3]) if k[0] != 'outfit' else k[3] for t in TEMPLATES] for k in kinds] + \
           [[t.format(f'{w} {x}') for t in ('a {}', 'a photo of a {}.') for w in c[1].split('|') for x in THINGS] for c in colours]


def smaller(source, target):
    """Weights as whole numbers of 8 bits; the sums stay as exact as before."""
    from ai_edge_quantizer import quantizer, recipe
    q = quantizer.Quantizer(str(source))
    q.load_quantization_recipe(recipe.dynamic_wi8_afp32())
    q.quantize().export_model(str(target), overwrite=True)


# ─── TinyCLIP ────────────────────────────────────────────────────────────────

def words(sd):
    """One direction for each kind and color: the average of its sentences."""
    import open_clip, torch, torch.nn.functional as F
    torch.set_num_threads(2)
    p = 'text_encoder_without_ddp.'
    g = lambda k: sd[p + k].float()
    groups = sentences()
    token = open_clip.SimpleTokenizer()([s for g in groups for s in g])
    out = []
    with torch.no_grad():
        for at in range(0, len(token), 32):
            t = token[at:at + 32]
            x = g('token_embedding.weight')[t] + g('positional_embedding')
            for b in blocks(sd, p):
                x = torch_block(x, sd, b, F, torch)
            x = F.layer_norm(x, x.shape[-1:], g('ln_final.weight'), g('ln_final.bias'))
            out.append(F.normalize(x[torch.arange(len(t)), t.argmax(-1)] @ g('text_projection'), dim=-1))
        e = [part.mean(0) for part in torch.cat(out).split([len(g) for g in groups])]
        return F.normalize(torch.stack(e), dim=-1).numpy()


def blocks(sd, p):
    ids = sorted({int(k[len(p + 'transformer.resblocks.'):].split('.')[0]) for k in sd if k.startswith(p + 'transformer.resblocks.')})
    return [f'{p}transformer.resblocks.{i}.' for i in ids]


def torch_block(x, sd, b, F, torch):
    g = lambda k: sd[b + k].float()
    n, l, _ = x.shape
    if b + 'attn.in_proj_weight' in sd:  # the smallest models left some out
        q = F.linear(F.layer_norm(x, x.shape[-1:], g('ln_1.weight'), g('ln_1.bias')), g('attn.in_proj_weight'), g('attn.in_proj_bias'))
        q = q.reshape(n, l, 3, -1, 64).permute(2, 0, 3, 1, 4)
        a = q[0] @ q[1].transpose(-1, -2) / 8 + torch.full((l, l), float('-inf')).triu(1)
        x = x + F.linear((a.softmax(-1) @ q[2]).transpose(1, 2).reshape(n, l, -1), g('attn.out_proj.weight'), g('attn.out_proj.bias'))
    if b + 'mlp.c_fc.weight' in sd:
        y = F.linear(F.layer_norm(x, x.shape[-1:], g('ln_2.weight'), g('ln_2.bias')), g('mlp.c_fc.weight'), g('mlp.c_fc.bias'))
        x = x + F.linear(F.gelu(y), g('mlp.c_proj.weight'), g('mlp.c_proj.bias'))
    return x


def picture_half(sd, target):
    """The picture half in TensorFlow: 224 x 224 RGB from 0 to 255 in, how much
    it is like each kind and color out (before softmax)."""
    import tensorflow as tf
    p = 'image_encoder_without_ddp.visual.'
    w = {k[len(p):]: v.float().numpy() for k, v in sd.items() if k.startswith(p)}
    say = words(sd)
    gone = [b[len(p):] for b in blocks(sd, p)]

    def norm(x, k):
        mean = tf.reduce_mean(x, -1, keepdims=True)
        spread = tf.reduce_mean(tf.math.squared_difference(x, mean), -1, keepdims=True)
        return (x - mean) * tf.math.rsqrt(spread + 1e-5) * w[k + '.weight'] + w[k + '.bias']

    def dense(x, weight, bias):
        d = x.shape
        y = tf.matmul(tf.reshape(x, [-1, d[-1]]), weight.T) + bias
        return tf.reshape(y, [d[0], d[1], weight.shape[0]])

    mean, spread = np.float32([0.48145466, 0.4578275, 0.40821073]) * 255, np.float32([0.26862954, 0.26130258, 0.27577711]) * 255

    @tf.function(input_signature=[tf.TensorSpec([1, 224, 224, 3], tf.float32, 'photo')])
    def run(photo):
        x = tf.nn.conv2d((photo - mean) / spread, w['conv1.weight'].transpose(2, 3, 1, 0), 32, 'VALID')
        x = tf.reshape(x, [1, 49, x.shape[-1]])
        x = norm(tf.concat([w['class_embedding'][None, None], x], 1) + w['positional_embedding'], 'ln_pre')
        for b in gone:
            if b + 'attn.in_proj_weight' in w:
                y, qw, qb = norm(x, b + 'ln_1'), w[b + 'attn.in_proj_weight'], w[b + 'attn.in_proj_bias']
                n = qw.shape[0] // 3
                q, k, v = [tf.transpose(tf.reshape(dense(y, qw[i * n:(i + 1) * n], qb[i * n:(i + 1) * n]), [50, n // 64, 64]), [1, 0, 2]) for i in range(3)]
                a = tf.nn.softmax(tf.matmul(q, k, transpose_b=True) / 8)
                y = tf.reshape(tf.transpose(tf.matmul(a, v), [1, 0, 2]), [1, 50, n])
                x += dense(y, w[b + 'attn.out_proj.weight'], w[b + 'attn.out_proj.bias'])
            if b + 'mlp.c_fc.weight' in w:
                y = dense(norm(x, b + 'ln_2'), w[b + 'mlp.c_fc.weight'], w[b + 'mlp.c_fc.bias'])
                x += dense(tf.nn.gelu(y), w[b + 'mlp.c_proj.weight'], w[b + 'mlp.c_proj.bias'])
        e = tf.matmul(norm(x[:, 0], 'ln_post'), w['proj'])
        return tf.matmul(tf.math.l2_normalize(e, -1), say.T) * 100

    make = tf.lite.TFLiteConverter.from_concrete_functions([run.get_concrete_function()])
    target.write_bytes(make.convert())


def main():
    args = argparse.ArgumentParser()
    args.add_argument('--cache', type=pathlib.Path, default=HERE / '.cache')
    args.add_argument('--out', type=pathlib.Path, default=OUT)
    a = args.parse_args()
    a.cache.mkdir(parents=True, exist_ok=True)
    a.out.mkdir(parents=True, exist_ok=True)

    (a.out / 'touch.tflite').write_bytes(fetch('touch.tflite', a.cache).read_bytes())
    smaller(fetch('wear.tflite', a.cache), a.out / 'wear.tflite')
    with zipfile.ZipFile(fetch('pose.task', a.cache)) as z:
        (a.out / 'pose.tflite').write_bytes(z.read('pose_landmarks_detector.tflite'))

    import torch
    sd = torch.load(fetch('tinyclip.pt', a.cache), map_location='cpu', weights_only=True)['state_dict']
    exact = a.cache / 'kind-exact.tflite'
    picture_half(sd, exact)
    smaller(exact, a.out / 'kind.tflite')
    for f in sorted(a.out.glob('*.tflite')):
        print(f.name, f.stat().st_size)


if __name__ == '__main__':
    main()
