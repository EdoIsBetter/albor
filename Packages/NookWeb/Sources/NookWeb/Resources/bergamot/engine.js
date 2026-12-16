// Albor translation engine: Mozilla's Bergamot (MPL-2.0) running in a hidden page that Albor owns.
// Pages never see it. Swift loads language pairs and sends it text; it answers with translations.
(function () {
    const ROOT = 'albor-translate://app/';
    const ALIGNMENT = { model: 256, lex: 64, vocab: 64, srcvocab: 64, trgvocab: 64 };
    const MAX_PAIRS = 3;

    let bergamot = null;
    let service = null;
    const pairs = new Map(); // id -> { models: [TranslationModel], memory: [AlignedMemory] }

    function start() {
        return new Promise(async (resolve, reject) => {
            try {
                const wasmBinary = await (await fetch(ROOT + 'engine/bergamot-translator.wasm')).arrayBuffer();
                const instance = loadBergamot({
                    INITIAL_MEMORY: 41943040,
                    print() {},
                    onAbort() { reject(new Error('The translation engine stopped while starting.')); },
                    onRuntimeInitialized: async () => {
                        await Promise.resolve();
                        bergamot = instance;
                        service = new bergamot.BlockingService({ cacheSize: 0 });
                        resolve();
                    },
                    wasmBinary: wasmBinary
                });
            } catch (error) { reject(error); }
        });
    }

    function textConfig(options) {
        const indent = '            ';
        let out = '\n';
        for (const [key, value] of Object.entries(options)) { out += indent + key + ': ' + value + '\n'; }
        return out + indent;
    }

    async function fetchAligned(url, alignment) {
        const response = await fetch(url);
        if (!response.ok) { throw new Error('Missing model file ' + url); }
        const buffer = await response.arrayBuffer();
        const memory = new bergamot.AlignedMemory(buffer.byteLength, alignment);
        memory.getByteArrayView().set(new Uint8Array(buffer));
        return memory;
    }

    async function buildModel(step, kept) {
        const files = step.files;
        const memory = {};
        for (const [kind, name] of Object.entries(files)) {
            memory[kind] = await fetchAligned(ROOT + 'models/' + name, ALIGNMENT[kind]);
            kept.push(memory[kind]);
        }
        const vocabs = new bergamot.AlignedMemoryList();
        if (memory.vocab) {
            vocabs.push_back(memory.vocab);
        } else {
            vocabs.push_back(memory.srcvocab);
            vocabs.push_back(memory.trgvocab);
        }
        const precision = files.model.endsWith('intgemm8.bin') ? 'int8shiftAll' : 'int8shiftAlphaAll';
        const config = textConfig({
            'beam-size': '1', 'normalize': '1.0', 'word-penalty': '0', 'max-length-break': '128',
            'mini-batch-words': '1024', 'workspace': '128', 'max-length-factor': '2.0', 'skip-cost': 'true',
            'cpu-threads': '0', 'quiet': 'true', 'quiet-translation': 'true',
            'gemm-precision': precision, 'alignment': 'soft'
        });
        return new bergamot.TranslationModel(step.from, step.to, config, memory.model, memory.lex || null, vocabs, null);
    }

    function release(id) {
        const entry = pairs.get(id);
        if (!entry) { return; }
        for (const model of entry.models) { try { model.delete(); } catch (e) {} }
        for (const memory of entry.memory) { try { memory.delete(); } catch (e) {} }
        pairs.delete(id);
    }

    function translateOne(entry, text, isHTML) {
        const messages = new bergamot.VectorString();
        const options = new bergamot.VectorResponseOptions();
        try {
            messages.push_back(text);
            options.push_back({ qualityScores: false, alignment: true, html: isHTML });
            const responses = entry.models.length === 1
                ? service.translate(entry.models[0], messages, options)
                : service.translateViaPivoting(entry.models[0], entry.models[1], messages, options);
            return responses.get(0).getTranslatedText();
        } finally {
            messages.delete();
            options.delete();
        }
    }

    window.albor = {
        ready: start(),

        // steps: [{ from, to, files: { model, lex, vocab | srcvocab, trgvocab } }]; one step, or
        // two when the pair goes through English.
        async load(id, steps) {
            await this.ready;
            if (pairs.has(id)) { const entry = pairs.get(id); pairs.delete(id); pairs.set(id, entry); return; }
            while (pairs.size >= MAX_PAIRS) { release(pairs.keys().next().value); }
            const kept = [];
            const models = [];
            for (const step of steps) { models.push(await buildModel(step, kept)); }
            pairs.set(id, { models: models, memory: kept });
        },

        // items: [{ id, text, html }] -> [[id, translated]]
        async translate(id, items) {
            const entry = pairs.get(id);
            if (!entry) { throw new Error('Language pair not loaded'); }
            const out = [];
            for (const item of items) {
                if (!item.text.trim()) { out.push([item.id, item.text]); continue; }
                out.push([item.id, translateOne(entry, item.text, item.html)]);
            }
            return out;
        },

        unload(id) { release(id); }
    };
})();
