// dps_police screens: security camera feed, helicopter camera, fingerprint scanner.
// Everything a player can influence (a plate, a camera name) is written as plain text, never HTML.

const el = (id) => document.getElementById(id);
const text = (id, value) => { el(id).textContent = String(value ?? ''); };
const post = (name) => fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: '{}' });

const KMH_TO_MPH = 0.621371;

// Security camera

const Camera = {
    open(label, connected, cameraId, time) {
        const now = new Date();
        el('cam').hidden = false;
        el('cam-block').hidden = !!connected;
        text('cam-ip', '145.101.0.' + cameraId);
        el('cam-state').classList.toggle('off', !connected);
        if (connected) {
            text('cam-label', label);
            text('cam-state', 'Connected');
            text('cam-date', now.getDate() + '/' + (now.getMonth() + 1) + '/' + now.getFullYear());
            text('cam-time', '00:' + time);
        } else {
            text('cam-label', 'No signal');
            text('cam-state', 'Failed');
            text('cam-date', '--');
            text('cam-time', '--');
        }
    },
    close() {
        el('cam').hidden = true;
        el('cam-block').hidden = true;
    },
};

// Helicopter camera

const Heli = {
    open() {
        el('heli').hidden = false;
        el('heli-info').hidden = true;
        el('heli-scan').style.width = '0%';
    },
    scan(value) {
        el('heli-scan').style.width = (Number(value) || 0) + '%';
    },
    info(data) {
        el('heli-info').hidden = false;
        el('heli-scan').style.width = '100%';
        text('heli-model', data.model);
        text('heli-plate', data.plate);
        text('heli-street', data.street);
        text('heli-speed', Math.round((Number(data.speed) || 0) * KMH_TO_MPH) + ' MPH');
    },
    // The server's answer on the locked plate. No answer yet: no tag.
    plate(flagged) {
        const tag = el('heli-flag');
        tag.hidden = typeof flagged !== 'boolean';
        tag.classList.toggle('off', flagged === true);
        tag.textContent = flagged === true ? 'Flagged' : 'Clear';
    },
    marker(kind) {
        el('heli-marker').hidden = !kind;
        text('heli-marker-kind', kind);
    },
    hints(list) {
        const strip = el('heli-hints');
        strip.replaceChildren();
        if (!Array.isArray(list)) return;
        for (const hint of list) {
            if (!hint || !hint.key) continue;
            const item = document.createElement('span');
            item.className = 'hint';
            const key = document.createElement('span');
            key.className = 'key';
            key.textContent = String(hint.key).toUpperCase();
            const word = document.createElement('span');
            word.className = 'k';
            word.textContent = String(hint.word ?? '');
            item.append(key, word);
            strip.append(item);
        }
        strip.hidden = strip.children.length === 0;
    },
    // 0 everything, 1 street only, 2 the sight and scan bar only
    mode(value) {
        const mode = Number(value) || 0;
        el('heli').classList.toggle('street-only', mode === 1);
        el('heli').classList.toggle('minimal', mode === 2);
    },
    clear() {
        el('heli-info').hidden = true;
        this.plate();
    },
    close() {
        el('heli').hidden = true;
        el('heli-info').hidden = true;
        el('heli-scan').style.width = '0%';
        this.plate();
    },
};

// Fingerprint scanner. It only sends a scan while it is on screen.

const Print = {
    isOpen: false,
    open() {
        this.isOpen = true;
        text('print-id', 'No result');
        el('print').hidden = false;
    },
    close() {
        // Always tell the game, even if the scanner is not showing: that call is what gives the
        // player their mouse and keyboard back.
        this.isOpen = false;
        el('print').hidden = true;
        post('closeFingerprint');
    },
    update(id) {
        text('print-id', id ?? 'No result');
    },
};

el('print-scan').addEventListener('click', () => {
    if (Print.isOpen) post('doFingerScan');
});

document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') Print.close();
});

window.addEventListener('message', (event) => {
    const data = event.data;
    // Ignore anything that is not one of our own messages.
    if (!data || typeof data !== 'object' || typeof data.type !== 'string') return;

    switch (data.type) {
        case 'enablecam': Camera.open(data.label, data.connected, data.id, data.time); break;
        case 'disablecam': Camera.close(); break;
        case 'updatecam': text('cam-label', data.label); break;
        case 'updatecamtime': text('cam-time', '00:' + data.time); break;
        case 'heliopen': Heli.open(); break;
        case 'heliclose': Heli.close(); break;
        case 'heliscan': Heli.scan(data.scanvalue); break;
        case 'heliupdateinfo': Heli.info(data); break;
        case 'disablescan': Heli.clear(); break;
        case 'heliplate': Heli.plate(data.flagged); break;
        case 'helimarker': Heli.marker(data.kind); break;
        case 'helihints': Heli.hints(data.hints); break;
        case 'helimode': Heli.mode(data.mode); break;
        case 'fingerprintOpen': Print.open(); break;
        case 'fingerprintClose': Print.close(); break;
        case 'updateFingerprintId': Print.update(data.fingerprintId); break;
    }
});
