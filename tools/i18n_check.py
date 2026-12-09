#!/usr/bin/env python3
"""检查界面文字资源：base（英文）和 zh_CN（简体中文）的键是否一致、%s 个数是否相同，
代码里 tr('键') 用到的键是否都有定义，以及代码里是否还有没挪进资源的中文。
用法：python3 tools/i18n_check.py"""
import json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
RES = os.path.join(ROOT, 'entry/src/main/resources')
CODE_DIRS = [os.path.join(ROOT, 'entry/src/main/ets')]
HAN = re.compile(r'[一-鿿]')


def load(lang):
    out = {}
    d = os.path.join(RES, lang, 'element')
    for f in sorted(os.listdir(d)):
        if f.startswith('string') and f.endswith('.json'):
            for item in json.load(open(os.path.join(d, f), encoding='utf-8'))['string']:
                assert item['name'] not in out, f'{lang}: 重复的键 {item["name"]}'
                out[item['name']] = item['value']
    return out


def code_without_comments(src):
    src = re.sub(r'/\*.*?\*/', '', src, flags=re.S)
    return '\n'.join(re.sub(r'(^|\s)//.*$', '', line) for line in src.split('\n'))


errors = []
base, zh = load('base'), load('zh_CN')
for k in sorted(set(base) ^ set(zh)):
    errors.append(f'只在 {"base" if k in base else "zh_CN"} 里有：{k}')
for k in sorted(set(base) & set(zh)):
    if base[k].count('%s') != zh[k].count('%s'):
        errors.append(f'%s 个数不一致：{k}')
    if HAN.search(base[k]) and k not in ('prov_wifi_desc',):
        errors.append(f'英文里有中文：{k}')

used = set()
for d in CODE_DIRS:
    for dp, dn, fn in os.walk(d):
        for f in fn:
            if not f.endswith('.ets') or f == 'I18n.ets':
                continue
            p = os.path.join(dp, f)
            src = code_without_comments(open(p, encoding='utf-8').read())
            used |= set(re.findall(r"\btr\(\s*'([a-zA-Z0-9_]+)'", src))
            used |= set(re.findall(r"'((?:face_tag|cfg_rotation_hint)_[a-z_]+)'", src))
            for i, line in enumerate(src.split('\n'), 1):
                if HAN.search(line) and 'hilog' not in line:
                    errors.append(f'代码里还有中文：{os.path.relpath(p, ROOT)}:{i}: {line.strip()[:60]}')
for k in sorted(used - set(base)):
    errors.append(f'代码用到但没定义：{k}')
unused = sorted(set(base) - used - {'module_desc', 'EntryAbility_desc', 'EntryAbility_label'})

for e in errors:
    print('ERROR', e)
for k in unused:
    print('未使用', k)
print(f'{len(base)} 个键，{len(errors)} 个错误，{len(unused)} 个未使用')
sys.exit(1 if errors else 0)
