"""Make a VAPID key pair for web push, with plain Python (no Node, no packages).

    python -I ops/tools/make_vapid_keys.py

Prints two lines:
    VAPID_PUBLIC_KEY=...   goes in config.js AND in the Edge Function secrets
    VAPID_PRIVATE_KEY=...  goes ONLY in the Edge Function secrets

Never save the output in the repo, a file in the site, a chat or a report. Run it once; if the private key
ever leaks, make a new pair and every phone simply turns notifications on again.

Format: P-256 (prime256v1). Public key = uncompressed point (65 bytes), private key = 32 bytes, both
base64url without padding: the format web-push (npm) and browsers expect.
"""
import base64
import secrets

# NIST P-256 domain parameters.
P = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF
A = P - 3
B = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B
N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
G = (0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296,
     0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5)


def add(p, q):
    if p is None:
        return q
    if q is None:
        return p
    if p[0] == q[0] and (p[1] + q[1]) % P == 0:
        return None
    if p == q:
        lam = (3 * p[0] * p[0] + A) * pow(2 * p[1], -1, P) % P
    else:
        lam = (q[1] - p[1]) * pow(q[0] - p[0], -1, P) % P
    x = (lam * lam - p[0] - q[0]) % P
    return x, (lam * (p[0] - x) - p[1]) % P


def mul(k, pt):
    out = None
    while k:
        if k & 1:
            out = add(out, pt)
        pt = add(pt, pt)
        k >>= 1
    return out


def b64u(b):
    return base64.urlsafe_b64encode(b).rstrip(b'=').decode()


def main():
    d = secrets.randbelow(N - 1) + 1
    x, y = mul(d, G)
    assert (y * y - (x * x * x + A * x + B)) % P == 0, 'not on the curve'
    public = b'\x04' + x.to_bytes(32, 'big') + y.to_bytes(32, 'big')
    print('VAPID_PUBLIC_KEY=' + b64u(public))
    print('VAPID_PRIVATE_KEY=' + b64u(d.to_bytes(32, 'big')))


if __name__ == '__main__':
    main()
