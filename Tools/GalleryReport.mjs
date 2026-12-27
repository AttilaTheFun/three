// Read one complete benchmark per file. The desktop and phone runners
// produce the same JSON lines. Keep distinct Swift builds in separate files.
import { readFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';
import { pathToFileURL } from 'node:url';

function timing(runs, select) {
    const data = runs.map(select);
    if (data.every(x => x == null)) return null;
    for (const values of data) {
        if (!Array.isArray(values) || values.length !== runs[0].samples ||
            !values.every(t => Number.isFinite(t) && t >= 0))
            throw Error('Missing or invalid timing samples');
    }
    const sorted = data.flat().sort((a,b) => a - b);
    const percentile = q => sorted[Math.ceil(q * sorted.length) - 1];
    return {medianMs: percentile(.5), p95Ms: percentile(.95)};
}

export function pool(runs, refreshHz = null) {
    if (!runs.length) throw Error('Empty benchmark');
    if (refreshHz !== null && (!Number.isFinite(refreshHz) || refreshHz <= 0))
        throw Error('Expected a positive refresh rate in Hz');
    const fields = ['demo', 'count', 'shadows', 'warm', 'samples', 'profile', 'commit', 'galleryBuild',
        'width', 'height', 'dpr', 'hostDpr', 'adapterInfo', 'userAgent',
        'chrome', 'software', 'trianglesPerFrame'];
    const first = runs[0];
    for (const run of runs) {
        if ((first.idle === undefined) !== (run.idle === undefined) ||
            (run.idle !== undefined && (!Array.isArray(run.idle) || run.idle.length !== 60 ||
                !run.idle.every(t => Number.isFinite(t) && t > 0))))
            throw Error('Incomplete idle animation intervals');
        if (run.image) throw Error('Keep image comparisons separate from timing runs');
        if (!run.engine || !run.demo || typeof run.profile !== 'boolean' ||
            !Number.isSafeInteger(run.samples) || run.samples <= 0 ||
            !Array.isArray(run.intervals) || !run.intervals.every(t => t > 0) || !Array.isArray(run.drawCalls) ||
            !run.drawCalls.length || !run.drawCalls.every(n => Number.isSafeInteger(n) && n > 0))
            throw Error('Expected a complete GalleryBench JSON record');
        for (const field of fields) {
            if (!isDeepStrictEqual(first[field], run[field]))
                throw Error('Different ' + field + ' in the same file');
        }
    }
    return Array.from(Map.groupBy(runs, r => r.engine), ([engine, trials]) => {
        const {batch, format} = trials[0];
        if (trials.some(r => r.batch !== batch)) throw Error('Different batch sizes for ' + engine);
        if (trials.some(r => r.format !== format)) throw Error('Different canvas formats for ' + engine);
        const pacing = timing(trials, r => r.intervals);
        const dt = trials.flatMap(r => r.intervals);
        const periods = first.idle ? trials.map(r => [...r.idle].sort((a,b) => a - b)[29]) : null;
        const over = refreshHz !== null ? dt.filter(t => t > 1500 / refreshHz).length :
            periods && trials.reduce((count, r, i) =>
                count + r.intervals.filter(t => t > 1.5 * periods[i]).length, 0);
        const peak = field => trials.every(r => Number.isFinite(r.memory?.[field]))
            ? Math.max(...trials.map(r => r.memory[field])) : null;
        return {engine, format, batch, runs: trials.length, frames: dt.length,
            submissionsPerSecond: dt.length * 1000 / dt.reduce((a,b) => a + b, 0),
            ...pacing, over25ms: dt.filter(t => t > 25).length,
            // These are queue submissions. Only a presentation trace can
            // establish how many pictures actually reached the display.
            idleHz: periods?.map(t => 1000 / t) ?? null, overOneAndHalfPeriods: over,
            cpuCallback: timing(trials, r => r.cpu),
            gpuPasses: timing(trials, r => r.gpu?.total),
            draws: [...new Set(trials.flatMap(r => r.drawCalls))].sort((a,b) => a - b),
            peakBufferBytes: peak('peakBufferBytes'), wasmLinearBytes: peak('wasmLinearBytes')};
    });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
    const files = process.argv.slice(2);
    const rate = process.env.REFRESH_HZ === undefined ? null : Number(process.env.REFRESH_HZ);
    if (!files.length) throw Error('Usage: node Tools/GalleryReport.mjs <results.jsonl> ...');
    const ms = t => t ? t.medianMs.toFixed(2) + ' / ' + t.p95Ms.toFixed(2) : '—';
    for (const file of files) {
        const runs = readFileSync(file, 'utf8').split(/\r?\n/).filter(s => s.trim()).map(s => JSON.parse(s));
        const rows = pool(runs, rate);
        const {demo, count, shadows, adapterInfo, profile, warm, galleryBuild} = runs[0];
        const gpu = [adapterInfo?.vendor, adapterInfo?.architecture].filter(Boolean).join(' ');
        console.log([file, galleryBuild, demo, count, shadows ? 'shadows' : '', gpu,
            adapterInfo?.isFallbackAdapter ? 'fallback adapter' : '',
            profile ? 'profiled' : 'unprofiled', warm + ' warmup frames',
            'median / p95 in ms'].filter(Boolean).join(' · ') + '\n');
        const threshold = rate !== null ? '>1.5 periods at ' + rate + ' Hz' :
            rows[0].idleHz ? '>1.5 idle periods' : '>25 ms';
        for (const row of rows) if (row.idleHz) {
            console.log(row.engine + ' idle animation Hz per run · ' + row.idleHz.map(hz => hz.toFixed(1)).join(', ') + '\n');
        }
        console.log('| Engine | Canvas | Batch | Runs | Frames | Submissions/s | Interval ms | ' + threshold + ' | Callback ms | GPU ms | Draws | Peak buffer bytes | Wasm bytes |');
        console.log('|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|');
        for (const r of rows) {
            console.log('| ' + [r.engine, r.format, r.batch ?? '—', r.runs, r.frames, r.submissionsPerSecond.toFixed(2), ms(r),
                r.overOneAndHalfPeriods ?? r.over25ms, ms(r.cpuCallback), ms(r.gpuPasses), r.draws.join(', '),
                r.peakBufferBytes ?? '—', r.wasmLinearBytes ?? '—'].join(' | ') + ' |');
        }
        console.log('');
    }
}
