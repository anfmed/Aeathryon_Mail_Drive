#!/usr/bin/env python3
"""Writes docs/PROVIDER_REFERENCE.md from the two Dart catalogs. Run after editing a catalog."""
import pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
CONST = {  # identifiers used as `verification: _x` in the catalogs
    '_cm': 'verified: docs.cryptomator.org "supported cloud services" (secondary source)',
    '_u': 'UNVERIFIED: general knowledge, not re-checked in this project',
    '_guess': 'UNVERIFIED: general knowledge, not re-checked in this project',
    '_v': 'verified: ',
}

def matching_paren(s, i):
    """index of the ')' that closes the '(' at s[i], skipping string literals."""
    depth = 0
    while i < len(s):
        c = s[i]
        if c == "'":
            i += 1
            while s[i] != "'":
                i += 2 if s[i] == '\\' else 1
        elif c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ValueError('unbalanced')

def string_value(body, key):
    m = re.search(r'\b' + key + r':\s*', body)
    if not m:
        return ''
    i, out = m.end(), []
    while i < len(body):
        if body[i] == "'":
            j = i + 1
            while body[j] != "'":
                j += 2 if body[j] == '\\' else 1
            out.append(body[i + 1:j].replace("\\'", "'").replace('\\n', ' '))
            i = j + 1
            while i < len(body) and body[i] in ' \n':
                i += 1
            if i < len(body) and body[i] == "'":
                continue
            break
        ident = re.match(r'[A-Za-z_]\w*', body[i:])
        if ident:
            out.append(CONST.get(ident.group(0), ident.group(0)))
        break
    text = ''.join(out)
    for k, v in CONST.items():
        text = text.replace('${' + k + '}', v)
    return text

def entries(path, cls):
    s = (root / path).read_text(encoding='utf-8')
    res = []
    for m in re.finditer(r'^  ' + cls + r'\(', s, re.M):
        a = m.end() - 1
        body = s[a:matching_paren(s, a) + 1]
        support = (re.search(r'support: \w+Support\.(\w+)', body) or [None, ''])[1]
        ver = string_value(body, 'verification')
        res.append((string_value(body, 'name'), support, string_value(body, 'note'), ver))
    return res

mail = entries('packages/mail_core/lib/src/provider_catalog.dart', 'MailProviderEntry')
drive = entries('packages/drive_core/lib/src/drive_catalog.dart', 'DriveProviderEntry')
yes = lambda v: 'yes' if v.startswith('verified') else 'NO — unverified'
L = ['# PROVIDER_REFERENCE (generated — do not edit; edit the catalogs, then run `python3 tools/gen_provider_reference.py`)\n',
     'Every provider the apps know, how it connects, and whether the facts were checked against a source in this project.\n',
     f'## Email ({len(mail)} entries)\n', '| Provider | Connects via | Facts checked | Note |', '|---|---|---|---|']
L += [f'| {n} | {sup} | {yes(v)} | {note or "—"} |' for n, sup, note, v in mail]
L += ['', f'## Cloud storage ({len(drive)} entries)\n', '| Provider | Status | Facts checked | Note |', '|---|---|---|---|']
L += [f'| {n} | {sup} | {yes(v)} | {(note or "—")} |' for n, sup, note, v in drive]
L += ['', 'Email legend — ready: address + password · appPassword: address + app-specific password · oauth: "Continue with…" · bridge: needs a desktop helper · notSupported: the service has no IMAP/SMTP.',
      'Storage legend — ready: sign in now · webdavPreset: username + password, address built in · helperApp: needs MEGAcmd/rclone on a computer · experimental: written, unverified · planned: not built · unavailable: no public access exists.']
(root / 'docs/PROVIDER_REFERENCE.md').write_text('\n'.join(L) + '\n', encoding='utf-8')
print(f'wrote docs/PROVIDER_REFERENCE.md: {len(mail)} mail + {len(drive)} storage entries; '
      f'verified: {sum(v.startswith("verified") for *_, v in mail)} / {sum(v.startswith("verified") for *_, v in drive)}')
