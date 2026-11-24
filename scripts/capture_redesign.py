#!/usr/bin/env python3
"""Capture isolated DEBUG UI scenarios on one already-booted iPhone; never boots devices."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import time
from PIL import Image

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--device', required=True)
parser.add_argument('--output', default='.impeccable/review')
parser.add_argument('--case', action='append', dest='selected')
args = parser.parse_args()
environment = dict(os.environ)
environment.setdefault('DEVELOPER_DIR', '/Applications/Xcode.app/Contents/Developer')

def simctl(*arguments):
    result = subprocess.run(['xcrun', 'simctl', *arguments], env=environment,
                            check=True, capture_output=True, text=True)
    return result.stdout.strip()

inventory = json.loads(simctl('list', 'devices', '--json'))
booted = [device for devices in inventory['devices'].values() for device in devices if device['state'] == 'Booted']
if len(booted) != 1 or booted[0]['udid'] != args.device:
    raise SystemExit('Exactly the requested device must already be booted. No devices were changed.')
original_size = simctl('ui', args.device, 'content_size')
output = Path(args.output)
output.mkdir(parents=True, exist_ok=True)
cases = [
    ('home-light','home','light','large'), ('home-dark','home','dark','large'),
    ('recording-light','recording','light','large'), ('recording-dark','recording','dark','large'),
    ('review-light','review','light','large'), ('review-dark','review','dark','large'),
    ('reminders-light','reminders','light','large'), ('reminders-dark','reminders','dark','large'),
    ('library-light','library','light','large'), ('detail-light','detail','light','large'),
    ('detail-dark','detail','dark','large'), ('editor-light','editor','light','large'),
    ('projects-light','projects','light','large'), ('settings-light','settings','light','large'),
    ('offline-light','offline','light','large'), ('processing-light','processing','light','large'),
    ('compact-home','compact','light','large'),
    ('large-home','home','light','accessibility-extra-extra-extra-large'),
    ('large-recording','recording','dark','accessibility-extra-extra-extra-large'),
    ('large-editor','editor','light','accessibility-extra-extra-extra-large'),
    ('editor-missing-light','editor-missing-date','light','large'),
    ('editor-missing-dark','editor-missing-date','dark','large'),
    ('editor-date-light','editor-date','light','large'),
    ('editor-date-dark','editor-date','dark','large'),
    ('editor-note-dark','editor-note','dark','large'),
    ('editor-project-light','editor-project','light','large'),
    ('large-editor-missing','editor-missing-date','dark','accessibility-extra-extra-extra-large'),
    ('large-reminders','reminders','light','accessibility-extra-extra-extra-large'),
    ('composer-short-dark','composer-short','dark','large'),
    ('composer-multiline-dark','composer-multiline','dark','large'),
    ('composer-multiline-light','composer-multiline','light','large'),
    ('composer-long-dark','composer-long','dark','large'),
    ('large-composer','composer-multiline','dark','accessibility-extra-extra-extra-large'),
]
if args.selected:
    unknown = set(args.selected) - {case[0] for case in cases}
    if unknown:
        raise SystemExit(f'Unknown cases: {unknown}')
    cases = [case for case in cases if case[0] in args.selected]
records = []
try:
    for name, screen, appearance, text_size in cases:
        simctl('ui', args.device, 'content_size', text_size)
        simctl('launch', '--terminate-running-process', args.device, 'com.personal.musaidi',
               '-redesign-preview', '-redesign-screen', screen, '-appAppearance', appearance)
        time.sleep(5 if not records else 2.5)
        target = output / f'phone-{name}.png'
        simctl('io', args.device, 'screenshot', str(target))
        if screen != 'compact':
            expected_background = (247, 242, 233) if appearance == 'light' else (33, 29, 25)
            for attempt in range(4):
                with Image.open(target) as captured:
                    settled = captured.convert('RGB').getpixel((20, 1000)) == expected_background
                if settled:
                    break
                time.sleep(1.5)
                simctl('io', args.device, 'screenshot', str(target))
            if not settled:
                raise RuntimeError(f'{name}: startup transition has not settled; screenshot rejected')
        records.append({'file': str(target), 'screen': screen, 'appearance': appearance,
                        'contentSize': text_size, 'device': args.device,
                        'data': 'in-memory synthetic DEBUG fixture',
                        'layout': '375x667 constrained SwiftUI viewport on the same simulator' if screen == 'compact' else 'native 390x844 viewport',
                        'audio': 'recording screenshot is visual only; microphone not started',
                        'capturedAtUTC': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())})
        print(f'Captured {name}', flush=True)
finally:
    simctl('ui', args.device, 'content_size', original_size)
    (output / 'capture-manifest.json').write_text(json.dumps({
        'device': booted[0]['name'], 'udid': args.device, 'originalContentSize': original_size,
        'capturedAtUTC': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()), 'captures': records,
    }, ensure_ascii=False, indent=2)+'\n')
