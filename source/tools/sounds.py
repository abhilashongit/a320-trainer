"""Builds the app's sound set from FlyByWire's Wwise project zip (CC BY-NC-SA 4.0, personal use).

usage: sounds.py <a32nx-wwise-master.zip or folder> <app folder> [--list]

Writes <app>/audio/fbw/*.wav (only the recordings the trainer uses, 16-bit) and <app>/data/sounds.json
(which recording plays when, with FlyByWire's volume and pitch curves).
"""
import io
import json
import re
import struct
import sys
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

import numpy as np

PREFIX = 'Play_Asobo_A320_NEO_'
# triggered sounds that matter for a parked aircraft: electrics, air, APU, pumps, calls, levers, warnings
WANTED_VARS = re.compile(
    r'APU_|ELEC_|VENTILATION|BRAKE_FAN|COND_PACK|EPUMP|HYD_PTU|FUELSYSTEM PUMP|FLAPS|SPOILERS|THROTTLE|'
    r'TRIM POSITION|SEATBELTS|NO_SMOKING|CALLS|EVAC|RCDR|MASTER_WARNING|MASTER_CAUTION|COCKPIT_DOOR|'
    r'AUTOPILOT_ACTIVE')
# engines, rolling and flying are not simulated yet; exterior emitters are not heard from a closed cockpit
SKIP_EVENTS = re.compile(r'ext\d*$|EXT$|out$|^O[A-Z]|^(L|R)Spool|rattle|wind|^gear(?!leverclick)')
# the windshield wipers and the rain on the flight deck, wanted by name: their variables are not systems values
WEATHER_EVENTS = re.compile(r'^wiper_|Rain[LR]$')
# the engines, as heard from the flight deck: anything keyed on an engine value that is not an outside-only emitter
ENGINE_VARS = re.compile(r'^(TURB ENG |ENGINE_)')
ENGINE_OUTSIDE = re.compile(r'EXT\d*$|^Swoosh|^Shut(Air|Screech)')


# the warning computer's aurals, as the aircraft's own sound.xml wires them (variables without the A32NX_ prefix):
# (sound, variable, lowest value that sounds, repeats while the value holds)
FWS = [('CRC', 'FWC_CRC', 0.5, True), ('improved_tone_caution', 'FWC_SC', 0.5, False),
       ('cavcharge', 'FWC_CAVALRY_CHARGE', 0.5, True), ('cchordloop', 'FWC_CCHORD', 1.0, True),
       ('aural_stall_new', 'AUDIO_STALL_WARNING', 1.0, True), ('autobrake_off', 'AUDIO_AUTOBRAKE_OFF', 1.0, False),
       ('aural_100above', 'FWS_AUDIO_100_ABOVE', 1.0, False), ('aural_minimumnew', 'FWS_AUDIO_MINIMUMS', 1.0, False),
       ('aural_speed', 'FWS_AUDIO_SPEED', 1.0, True), ('aural_pitch', 'FWS_AUDIO_PITCH', 1.0, True),
       ('new_retard', 'FWS_AUDIO_RETARD', 1.0, True), ('new_2_500', 'FWS_AUDIO_25_00', 1.0, False)] + [
       (f'new_{h}', f'FWS_AUDIO_{h}', 1.0, False) for h in (5, 10, 20, 30, 40, 50, 100, 200, 300, 400, 500, 1000, 2000, 2500)]
# sounds with no variable: asked for by a computer, or only part of the instructor's sound check
ON_REQUEST = ['3click', 'aural_crickets', 'aural_stall_stall', 'cchordshort', 'priorityleft', 'priorityright',
              'dualinput', 'aural_pullup_new', 'aural_sink_rate_new', 'aural_dontsink_new', 'aural_too_low_terrain',
              'aural_too_low_gear', 'aural_too_low_flaps', 'BuzzL', 'cockpit_cabin_call_fwd', 'mechhorn']


def number(text, fallback=None):
    try:
        return float(text)
    except (TypeError, ValueError):
        return fallback


class Source:
    """The project files, from the zip or from an unpacked folder."""

    def __init__(self, path):
        path = Path(path)
        self.zip = zipfile.ZipFile(path) if path.is_file() else None
        if self.zip:
            self.names = {n.split('/', 1)[1]: n for n in self.zip.namelist() if '/' in n}
        else:
            self.root = path
            self.names = {str(p.relative_to(path)): p for p in path.rglob('*') if p.is_file()}
        self.lower = {n.lower(): n for n in self.names}

    def read(self, name):
        real = self.names[self.lower[name.lower()]]
        return self.zip.read(real) if self.zip else real.read_bytes()


def properties(element):
    """Name -> (value, curves) for one object's own property list."""
    out = {}
    for p in element.findall('./PropertyList/Property'):
        value = p.get('Value')
        if value is None:
            value = p.findtext('./ValueList/Value')
        curves = []
        for rtpc in p.findall('./RTPCList/RTPC'):
            ref = rtpc.find('.//Reference[@Name="ControlInput"]/ObjectRef')
            points = [[number(q.findtext('XPos'), 0.0), number(q.findtext('YPos'), 0.0),
                       q.findtext('SegmentShape') or 'Linear'] for q in rtpc.findall('./Curve/PointList/Point')]
            if ref is not None and points:
                curves.append({'param': ref.get('Name'), 'points': points})
        out[p.get('Name')] = (value, curves)
    return out


class Project:
    def __init__(self, source):
        self.objects, self.parent, self.events = {}, {}, {}
        for name in source.names:
            if not name.endswith('.wwu'):
                continue
            if name.startswith('sound/Actor-Mixer Hierarchy/'):
                root = ET.fromstring(source.read(name))
                for element in root.iter():
                    for child in element.findall('./ChildrenList/*'):
                        self.parent[child] = element
                    if element.get('ID') and element.tag in ('Sound', 'RandomSequenceContainer', 'ActorMixer', 'Folder', 'WorkUnit'):
                        # a work unit appears twice; keep the copy that has children
                        if element.get('ID') not in self.objects or element.find('ChildrenList') is not None:
                            self.objects[element.get('ID')] = element
            elif name.startswith('sound/Events/'):
                for event in ET.fromstring(source.read(name)).iter('Event'):
                    self.events[event.get('Name').lower()] = event

    def chain(self, element):
        """The object and everything above it."""
        while element is not None:
            yield element
            up = self.parent.get(element)
            element = up

    def layer(self, sound, choices):
        """Volume, pitch, delay, looping and curves that apply to a sound (inherited values add up)."""
        volume = pitch = delay = 0.0
        curves, loop = [], False
        for node in self.chain(sound):
            own = properties(node)
            for key, (value, found) in own.items():
                if key == 'Volume':
                    volume += number(value, 0.0)
                    curves += [dict(c, prop='volume') for c in found]
                elif key == 'Pitch':
                    pitch += number(value, 0.0)
                    curves += [dict(c, prop='pitch') for c in found]
                elif key == 'InitialDelay':
                    delay += number(value, 0.0)
                elif key == 'IsLoopingEnabled' and str(value).lower() == 'true':
                    loop = True
            # extra level that Wwise applies while the listener is inside the aircraft
            for state in node.findall('./StateInfo/CustomStateList/CustomState'):
                ref = state.find('StateRef')
                if ref is not None and ref.get('Name') == 'INSIDE':
                    inside = properties(state.find('CustomState')) if state.find('CustomState') is not None else {}
                    volume += number(inside.get('Volume', (0, []))[0], 0.0)
        return {'volume': round(volume, 2), 'pitch': pitch, 'delay': delay, 'loop': loop, 'curves': curves,
                'choices': choices}

    def sources(self, sound):
        active = sound.find('./ActiveSourceList/ActiveSource')
        for source in sound.findall('./ChildrenList/AudioFileSource'):
            if active is None or source.get('ID') == active.get('ID'):
                own = properties(source)
                get = lambda key: number(own.get(key, (None, []))[0], -1.0)
                trim = [get('TrimBegin'), get('TrimEnd')]
                # the project's own loop region, in seconds (-0.001 means "from the start" or "to the end")
                override = str(own.get('OverrideWavLoop', ('', []))[0]).lower() == 'true'
                region = (max(get('LoopBegin'), 0.0), get('LoopEnd')) if override else None
                fades = [max(get('FadeInDuration'), 0.0), max(get('FadeOutDuration'), 0.0)]
                return {'file': source.findtext('AudioFile'), 'language': source.findtext('Language'), 'trim': trim,
                        'region': region, 'fades': fades}
        return None

    def layers(self, target):
        if target.tag == 'Sound':
            source = self.sources(target)
            return [self.layer(target, [source])] if source else []
        sounds = [e for e in target.iter('Sound')]
        if target.tag == 'RandomSequenceContainer':
            choices = [s for s in (self.sources(e) for e in sounds) if s]
            return [self.layer(sounds[0], choices)] if choices else []
        return [layer for e in sounds for layer in self.layers(e)]

    def event(self, name):
        event = self.events.get((PREFIX + name).lower())
        if event is None:
            return []
        out = []
        for action in event.findall('./ChildrenList/Action'):
            kind = properties(action).get('ActionType', ('1', []))[0]
            ref = action.find('.//Reference[@Name="Target"]/ObjectRef')
            if str(kind) != '1' or ref is None or ref.get('ID') not in self.objects:
                continue
            extra = number(properties(action).get('Delay', (0, []))[0], 0.0)
            for layer in self.layers(self.objects[ref.get('ID')]):
                layer['delay'] += extra
                out.append(layer)
        return out


def variable(attributes):
    """The name the systems process uses for a variable in sound.xml."""
    local = attributes.get('LocalVar')
    if local:
        return local[6:] if local.startswith('A32NX_') else local
    name = attributes.get('SimVar')
    if not name:
        return None
    index = attributes.get('Index', '0')
    return name if index in ('0', '') else f'{name}:{index}'


def condition(element):
    window = element.find('Range')
    out = {'var': variable(element.attrib)}
    if window is not None:
        # the project spells these both LowerBound and Lowerbound
        for key, name in (('lowerbound', 'min'), ('upperbound', 'max')):
            for attribute, value in window.attrib.items():
                if attribute.lower() == key:
                    out[name] = float(value)
    return out


def triggers(source):
    text = re.sub(r'<\?xml[^>]*\?>', '', source.read('sound.xml').decode('utf-8-sig'))
    root = ET.fromstring(text)
    out = []
    for section in ('SimVarSounds',):
        for sound in root.find(section).findall('Sound'):
            event = sound.get('WwiseEvent')
            main = variable(sound.attrib)
            if not main or sound.get('ViewPoint', '').lower() == 'outside':
                continue
            engine = bool(ENGINE_VARS.search(main)) and not ENGINE_OUTSIDE.search(event)
            if engine:
                # an emitter that is scaled by the exterior volume alone is heard from outside
                names = [r.get('RTPCName', '') for r in sound.findall('WwiseRTPC')]
                if 'LOCALVAR_A32NX_EXTERIOR_VOLUME' in names and 'LOCALVAR_A32NX_INTERIOR_ENG_VOLUME' not in names \
                        and sound.get('ViewPoint', '').lower() != 'inside':
                    engine = False
            if not engine and (not (WANTED_VARS.search(main) or WEATHER_EVENTS.search(event)) or SKIP_EVENTS.search(event)):
                continue
            params = {}
            for rtpc in sound.findall('WwiseRTPC'):
                name = rtpc.get('RTPCName') or ('LOCALVAR_' + rtpc.get('LocalVar', ''))
                params[name] = {'var': variable(rtpc.attrib), 'derived': rtpc.get('Derived', '').lower() == 'true',
                                'attack': number(rtpc.get('RTPCAttackTime'), 0.0),
                                'release': number(rtpc.get('RTPCReleaseTime'), 0.0)}
            out.append({
                'event': event, 'node': sound.get('NodeName', ''),
                'continuous': sound.get('Continuous', 'true').lower() == 'true',
                'when': condition(sound), 'requires': [condition(r) for r in sound.findall('Requires')],
                'fade': number(sound.get('FadeOutTime'), 0.0),
                'settle': number(sound.get('ContinuousStopDelay'), 0.0),
                'params': params,
            })
    for event, var, lowest, continuous in FWS:
        out.append({'event': event, 'node': 'SOUND_SPEAKER_LEFT', 'continuous': continuous,
                    'when': {'var': var, 'min': lowest}, 'requires': [], 'fade': 0.0, 'settle': 0.0, 'params': {}})
    return out


# 3D lever positions of the detents: max reverse stop, reverse idle, idle, climb, FLX/MCT and TOGA
THROTTLE_DETENTS = ((0.0, 'detent'), (17.5, 'IdleDetent'), (25.0, 'IdleDetent'),
                    (50.0, 'detent'), (75.0, 'detent'), (100.0, 'detent'))


def throttle_clicks(found):
    """The trainer's levers travel continuously and stop in each detent, so each one clicks exactly there."""
    def is_click(t):
        return t['event'] in ('detent', 'IdleDetent') and str(t['when']['var']).startswith('3D_THROTTLE_LEVER_POSITION_')
    template = next((t for t in found if is_click(t)), None)
    if template is None:
        return found
    out = [t for t in found if not is_click(t)]
    for n in (1, 2):
        for position, event in THROTTLE_DETENTS:
            out.append(dict(template, event=event, node=f'LEVER_THROTTLE_{n}', when={
                'var': f'3D_THROTTLE_LEVER_POSITION_{n}', 'min': position - 0.4, 'max': position + 0.4}))
    return out


def parameters(source):
    """Starting value and smoothing time of every game parameter."""
    out = {}
    for name in source.names:
        if name.startswith('sound/Game Parameters/') and name.endswith('.wwu'):
            for item in ET.fromstring(source.read(name)).iter('GameParameter'):
                own = properties(item)
                get = lambda key: number(own.get(key, (None, []))[0], 0.0)
                out[item.get('Name')] = [get('InitialValue'), get('FilterTimeUp'), get('FilterTimeDown')]
    return out


def read_wav(data):
    """(samples as float array [frames, channels], rate, loop points or None)."""
    assert data[:4] == b'RIFF' and data[8:12] == b'WAVE'
    at, fmt, pcm, loop = 12, None, None, None
    while at + 8 <= len(data):
        tag, size = data[at:at + 4], struct.unpack_from('<I', data, at + 4)[0]
        body = data[at + 8:at + 8 + size]
        if tag == b'fmt ':
            fmt = struct.unpack_from('<HHIIHH', body)
            if fmt[0] == 0xFFFE:
                fmt = (struct.unpack_from('<H', body, 24)[0],) + fmt[1:]
        elif tag == b'data':
            pcm = body
        elif tag == b'smpl' and len(body) >= 60 and struct.unpack_from('<I', body, 28)[0] > 0:
            loop = struct.unpack_from('<II', body, 44)
        at += 8 + size + (size & 1)
    kind, channels, rate, _, block, bits = fmt
    pcm = pcm[:len(pcm) // block * block]
    if kind == 3:
        values = np.frombuffer(pcm, '<f4' if bits == 32 else '<f8').astype(np.float32)
    elif kind == 1 and bits == 16:
        values = np.frombuffer(pcm, '<i2').astype(np.float32) / 32768.0
    elif kind == 1 and bits == 24:
        raw = np.frombuffer(pcm, np.uint8).reshape(-1, 3).astype(np.int32)
        v = raw[:, 0] | (raw[:, 1] << 8) | (raw[:, 2] << 16)
        values = (v - ((v & 0x800000) << 1)).astype(np.float32) / 8388608.0
    elif kind == 1 and bits == 32:
        values = np.frombuffer(pcm, '<i4').astype(np.float32) / 2147483648.0
    elif kind == 1 and bits == 8:
        values = (np.frombuffer(pcm, np.uint8).astype(np.float32) - 128.0) / 128.0
    else:
        raise ValueError(f'unsupported recording format {kind}/{bits}')
    return values.reshape(-1, channels), rate, loop


def write_wav(path, values, rate):
    pcm = np.clip(np.round(values * 32767.0), -32768, 32767).astype('<i2').tobytes()
    channels = values.shape[1]
    header = struct.pack('<4sI4s4sIHHIIHH4sI', b'RIFF', 36 + len(pcm), b'WAVE', b'fmt ', 16, 1, channels, rate,
                         rate * channels * 2, channels * 2, 16, b'data', len(pcm))
    path.write_bytes(header + pcm)


def prepare(values, rate, marked, trim, looping, region, fades):
    """Cuts a recording as the sound project says and returns (samples, loop points in samples or None).

    A looping recording plays its opening once (a contactor closing, a fan spinning up) and then repeats only
    the marked region. Treating the whole file as the loop would replay that opening for ever.
    """
    begin, end = trim
    first = int(begin * rate) if begin > 0 else 0
    last = min(int(end * rate), len(values)) if end > 0 else len(values)
    loop = None
    if looping:
        if region is not None:
            loop = [int(region[0] * rate) - first, (int(region[1] * rate) if region[1] > 0 else last) - first]
        elif marked:
            loop = [marked[0] - first, marked[1] - first + 1]
    values = values[first:last].copy()
    fade_in, fade_out = (int(f * rate) for f in fades)
    if 0 < fade_in <= len(values):
        values[:fade_in] *= np.linspace(0.0, 1.0, fade_in)[:, None]
    if not looping:
        if 0 < fade_out <= len(values):
            values[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)[:, None]
        return values, None
    if loop is None:
        loop = [0, len(values)]
    loop = [min(max(loop[0], 0), len(values) - 2), min(max(loop[1], 2), len(values))]
    if loop[1] <= loop[0]:
        loop = [0, len(values)]
    values = values[:loop[1]]
    # a sliver of a loop at the very end means "play once, then stay quiet" (the transformer-rectifier clunk)
    if loop[0] > 0 and loop[1] - loop[0] < rate // 10 and values[loop[0]:].std() < 0.5 * values[:loop[0]].std() + (
            1.0 if fade_out > 0 else 0.0):
        quiet = min(max(fade_out, rate // 50), loop[0])
        values[loop[0] - quiet:loop[0]] *= np.linspace(1.0, 0.0, quiet)[:, None]
        values[loop[0]:] = 0.0
        return values, loop
    # very long loops are shortened to keep the app small; the new join is cross-faded
    longest = int(rate * 24)
    joint = rate // 2
    if loop[1] - loop[0] > longest + joint:
        begin, cut = loop[0], loop[0] + longest
        ramp = np.linspace(0.0, 1.0, joint)[:, None]
        # the end of the shortened loop fades into what led up to its new start, so the wrap is not heard
        values[cut:cut + joint] = values[cut:cut + joint] * (1.0 - ramp) + values[begin:begin + joint] * ramp
        values = values[:cut + joint]
        loop = [begin + joint, cut + joint]
    # three thousandths of a second of blending removes any tick where the loop wraps round
    blend = min(rate * 3 // 1000, loop[0], (loop[1] - loop[0]) // 4)
    if blend > 1:
        ramp = np.linspace(0.0, 1.0, blend)[:, None]
        values[loop[1] - blend:loop[1]] = (values[loop[1] - blend:loop[1]] * (1.0 - ramp)
                                           + values[loop[0] - blend:loop[0]] * ramp)
    return values, loop


def main():
    source = Source(sys.argv[1])
    app = Path(sys.argv[2])
    project = Project(source)
    controls = json.loads((app / 'data/controls.json').read_text())['controls']
    controls = controls.values() if isinstance(controls, dict) else controls
    wanted = sorted({s for c in controls for s in c['sounds']})
    found_triggers = triggers(source)
    events, missing = {}, []
    for name in wanted + sorted({t['event'] for t in found_triggers} | set(ON_REQUEST) - set(wanted)):
        layers = project.event(name)
        if layers:
            events[name] = layers
        elif name not in missing:
            missing.append(name)
    found_triggers = [t for t in found_triggers if t['event'] in events]

    # recordings, looked up case-insensitively under Originals
    originals = {}
    for name in source.names:
        if name.lower().startswith('sound/originals/') and name.lower().endswith('.wav'):
            relative = name[len('sound/originals/'):].lower()
            originals[relative] = name
    files = {}
    for layers in events.values():
        for layer in layers:
            for choice in layer['choices']:
                path = choice['file'].replace('\\', '/').lower()
                folder = 'sfx/' if choice['language'] == 'SFX' else f"voices/{choice['language'].lower()}/"
                name = originals.get(folder + path) or originals.get(path)
                looping = layer['loop']
                # a recording that loops and one that plays once are prepared differently
                key = (name or '', tuple(choice['trim']), looping, choice['region'] if looping else None,
                       tuple(choice['fades']))
                choice['key'] = key
                if name:
                    files.setdefault(key, None)
    if '--list' in sys.argv:
        print(f'{len(events)} events, {len(found_triggers)} triggers, {len(files)} recordings; no sound for: {missing}')
        for key in files:
            print(key[0])
        return

    out = app / 'audio/fbw'
    out.mkdir(parents=True, exist_ok=True)
    (app / 'audio/.gdignore').write_text('')
    total = 0
    # numbered in a fixed order, the weather's recordings last, so that adding to the set renames nothing
    weather = {c['key'] for name, layers in events.items() if WEATHER_EVENTS.search(name)
               for layer in layers for c in layer['choices']}
    # the engines' recordings come after the weather's, and only those no other sound uses
    engine_events = {t['event'] for t in found_triggers if ENGINE_VARS.search(t['when']['var'] or '')}
    # (BuzzL is both: the instructor's sound check plays it, and the engine's thrust plays it)
    shared = {c['key'] for name, layers in events.items()
              if name not in engine_events or name in ON_REQUEST or name in wanted
              for layer in layers for c in layer['choices']}
    engine = {c['key'] for name in engine_events for layer in events[name] for c in layer['choices']} - shared

    def rank(key):
        return 2 if key in engine else 1 if key in weather else 0
    for number_, key in enumerate(sorted(files, key=lambda k: (rank(k), repr(k)))):
        name, trim, looping, region, fades = key
        values, rate, marked = read_wav(source.read(name))
        values, loop = prepare(values, rate, marked, trim, looping, region, fades)
        stem = re.sub(r'[^a-z0-9]+', '_', Path(name).stem.lower()).strip('_')
        target = f'{number_:03d}_{stem}.wav'
        files[key] = {'file': target, 'loop': loop, 'rate': rate, 'frames': len(values)}
        write_wav(out / target, values, rate)
        total += (out / target).stat().st_size

    for layers in events.values():
        for layer in layers:
            layer['choices'] = [files[c['key']] for c in layer['choices'] if c['key'] in files]
    events = {k: [l for l in v if l['choices']] for k, v in events.items()}
    events = {k: v for k, v in events.items() if v}
    found_triggers = throttle_clicks([t for t in found_triggers if t['event'] in events])
    used = {c['file'] for v in events.values() for l in v for c in l['choices']}
    for path in out.glob('*.wav'):
        if path.name not in used:
            total -= path.stat().st_size
            path.unlink()
    used_params = {c['param'] for v in events.values() for l in v for c in l['curves']}
    known = {k: v for k, v in parameters(source).items() if k in used_params}
    (app / 'data/sounds.json').write_text(json.dumps(
        {'events': events, 'triggers': found_triggers, 'parameters': known, 'missing': missing}, separators=(',', ':')))
    print(f'{len(events)} sounds, {len(found_triggers)} triggers, {len(used)} recordings, {total / 1e6:.0f} MB')
    if missing:
        print('no recording found for:', ', '.join(missing))


if __name__ == '__main__':
    main()
