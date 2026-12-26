"""Test bench for the PFD and ND: runs the real display pages in Chrome, sets the aircraft's signals, reads back what
is drawn (every word with its colour and place) and takes pictures. Used by states_pfd.py and states_nd.py."""
import json, os, pathlib, re, shutil, struct, subprocess, sys, threading, http.server, functools
from playwright.sync_api import sync_playwright

HERE = pathlib.Path(__file__).resolve().parent
NEW = pathlib.Path(os.environ.get('DISPLAYS', '/tmp/a320/disp/site'))
FW, NCD, FT, OK = 0, 1, 2, 3


def W(value=0.0, ssm=OK):
    """An ARINC 429 word as FlyByWire packs it into a variable."""
    return struct.unpack('<I', struct.pack('<f', value))[0] + ssm * 2 ** 32


def BITS(*numbers):
    return W(float(sum(1 << (n - 1) for n in numbers)))


FAIL, NONE = W(0, FW), W(0, NCD)


def serve(folder):
    class Quiet(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def end_headers(self):
            self.send_header('Cache-Control', 'no-store')
            super().end_headers()
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), functools.partial(Quiet, directory=str(folder)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return f'http://127.0.0.1:{server.server_port}'


class Bench:
    def __init__(self, page='PFD', side=1, folder=NEW, scale=1, gpu=False):
        self.p = sync_playwright().start()
        self.browser = self.p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        self.tab = self.browser.new_page(viewport={'width': 768, 'height': 768}, device_scale_factor=scale)
        self.log = []
        self.tab.on('console', lambda m: self.log.append(m.text) if m.type == 'error' else None)
        base = serve(folder)

        # the page's radio receivers work from the navigation database; the bench dictates what they hear
        def shim(route):
            text = (pathlib.Path(folder) / 'shim.js').read_text()
            old = 'const heard = radio(kind, key, u);'
            assert old in text
            route.fulfill(body=text.replace(old, 'const heard = window.HEARD?.[key] ?? radio(kind, key, u);'), content_type='text/javascript')
        self.tab.route('**/shim.js', shim)
        self.tab.add_init_script(f'window.INSTRUMENT_INDEX={side};window.HEARD={{}};window.CONFIG_TEST=1;')
        self.values = {}
        self.page, self.base = page, base

    def start(self, values):
        self.tab.goto(f'{self.base}/{self.page}.html')
        self.set(values)
        self.tab.evaluate("SIM.apply('@R\\tx\\n')")
        self.tab.wait_for_timeout(700)

    def set(self, values):
        heard = {k: v for k, v in values.items() if k.startswith(('NAV ', 'ADF ', 'RADIO_RECEIVER_'))}
        plain = {k: v for k, v in values.items() if k not in heard}
        self.values.update(values)
        self.tab.evaluate('([t, h]) => { SIM.apply(t); Object.assign(window.HEARD, h); }', [''.join(f'{v}\t{k}\n' for k, v in plain.items()), heard])

    def skip(self, seconds):
        self.tab.evaluate('s => TRAINER_DISPLAY.skip(s)', seconds)

    def wait(self, ms=250):
        self.tab.wait_for_timeout(ms)

    def words(self):
        return self.tab.evaluate('TRAINER_DISPLAY.glass.pen.words')

    def shot(self, path):
        self.tab.screenshot(path=str(path))

    def errors(self):
        return self.log + [str(e) for e in self.tab.evaluate('[...SIM.errors.entries()].map(String)')]

    def close(self):
        self.browser.close()
        self.p.stop()
