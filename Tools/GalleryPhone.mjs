// Build a local, static test folder for a phone without Playwright or a CDP port.
import { readdirSync, statSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { createHash } from 'node:crypto';

export function writeBundle(path, site, {config, schedule, html, modules, installMetrics, summarize, compareFrame, idleCadence}) {
    const app = readFileSync(join(site, 'index.html'), 'utf8');
    mkdirSync(path);
    const write = (name, text) => writeFileSync(join(path, name), text);
    // Identify the app and runtime before injecting measurement code. The
    // same build keeps its identity across workload and profile changes.
    const hash = createHash('sha256').update(app).update('\0');
    for (const name of readdirSync(site, {recursive: true}).sort()) {
        const file = join(site, name);
        if (statSync(file).isDirectory()) mkdirSync(join(path, 'swift', name), {recursive: true});
        else if (name !== 'index.html') {
            mkdirSync(dirname(join(path, 'swift', name)), {recursive: true});
            const bytes = readFileSync(file);
            hash.update(name).update('\0').update(String(bytes.length)).update('\0').update(bytes);
            write(join('swift', name), bytes);
        }
    }
    config = {...config, galleryBuild: hash.digest('hex')};
    for (const [name, data] of modules) {
        mkdirSync(dirname(join(path, name)), {recursive: true});
        write(name, data);
    }
    if (config.demo === 'marching') {
        const notes = readFileSync('Compatibility/Reference/README.md', 'utf8');
        write('Castle.md', notes.slice(notes.indexOf('## Swedish royal castle')));
    }
    if (config.demo === 'scatter') write('Flower.md', readFileSync('ThirdParty/Flower.md'));
    if (config.demo === 'fox') write('Fox.md', readFileSync('ThirdParty/Fox.md'));
    write('Three.js-LICENSE.txt', readFileSync('ThirdParty/Three.js-LICENSE'));

    // Both child documents render at the same logical and physical resolution.
    // The phone's native scale is retained on the containing page.
    write('measure.js', `
        Object.defineProperty(window, 'devicePixelRatio', {value: 1});
        (${installMetrics})(${JSON.stringify(config)});
    `);
    write('swift/index.html', '<!doctype html><script src="../measure.js"></script>' +
        app.replace(/<!doctype html>/i, ''));
    write('reference.html', '<!doctype html><script src="measure.js"></script>' + html);
    write('index.html', `<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=800">
<title>Gallery benchmark</title>
<style>
    body { margin:0; color:white; background:#14141a; font:24px system-ui }
    iframe { display:block; width:800px; height:600px; border:0 }
    pre { white-space:pre-wrap; font:18px monospace; padding:12px }
    a { color:#99daff; padding:12px }
</style>
<main></main>
<pre id="status"></pre>
<script type="module">
const summarize = ${summarize};
const compareFrame = ${compareFrame};
const idleCadence = ${idleCadence};
let reference;
const config = ${JSON.stringify(config)};
const schedule = ${JSON.stringify(schedule)};
const status = document.querySelector('#status');
const host = document.querySelector('main');
const results = window.galleryResults = [];
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const scale = devicePixelRatio;
try {
    for (const engine of schedule) {
        const idle = config.cadence ? await idleCadence() : undefined;
        const frame = document.createElement('iframe');
        const url = new URL(engine === 'three.js' ? 'reference.html' : 'swift/index.html', location.href);
        url.searchParams.set('ISO_THREE_DEMO', config.demo);
        url.searchParams.set('ISO_THREE_BENCHMARK', '1');
        url.searchParams.set('ISO_THREE_SHADOWS', config.shadows ? '1' : '0');
        url.searchParams.set('ISO_THREE_POSTER', '1');
        url.searchParams.set('ISO_THREE_COUNT', config.count);
        url.searchParams.set('ISO_THREE_BATCH', engine === 'Swift' ? '1024' : '1');
        frame.src = url;
        host.replaceChildren(frame);
        status.textContent += engine + '… ';
        const start = performance.now();
        while (!frame.contentWindow.benchResult) {
            if (frame.contentWindow.benchError) throw Error(frame.contentWindow.benchError);
            if (document.hidden) throw Error('Page hidden during measurement');
            if (performance.now() - start >= 180000) throw Error('Timeout');
            await sleep(250);
        }
        const result = summarize(frame.contentWindow.benchResult, {...config, engine});
        if (config.checkImage) {
            const {png, metrics} = await compareFrame({engine, reference}, frame.contentWindow.benchImage);
            reference ??= {engine, png};
            result.image = metrics;
            const link = document.createElement('a');
            link.href = png;
            link.download = config.demo + '-' + engine + '-' + (results.length + 1) + '.png';
            link.textContent = link.download;
            document.body.append(link, document.createElement('br'));
        }
        results.push({...result, idle, hostDpr: scale});
        status.textContent += result.fps.toFixed(2) + ' submissions/s\\n';
        frame.remove();
        await sleep(1500);
    }
    const link = document.createElement('a');
    link.href = URL.createObjectURL(new Blob([results.map(r => JSON.stringify(r)).join('\\n') + '\\n']));
    link.download = 'gallery.jsonl';
    link.textContent = 'Save results';
    document.body.append(link);
    window.galleryComplete = true;
} catch (e) {
    status.textContent += e.message;
    window.galleryError = e.message;
}
</script>`);
}
