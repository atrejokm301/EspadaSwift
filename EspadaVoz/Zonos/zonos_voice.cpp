#include "zonos_voice.h"

#include "ggml-cpu.h"
#include "npy.h"
#include "zac.h"
#include "zonos3.h"

#include <algorithm>
#include <exception>
#include <vector>

struct zonos_voice {
    zonos3_model model;
    zac_model decoder;
    std::vector<float> speaker;
    ggml_threadpool_t pool = nullptr;
    ~zonos_voice() {
        zac_free(decoder);
        zonos3_model_free(model);
        if (pool) ggml_threadpool_free(pool);
    }
};

zonos_voice *zonos_open(const char *backbone, const char *decoder, const char *voice, int threads) try {
    auto z = std::make_unique<zonos_voice>();
    std::vector<int64_t> shape;
    if (!npy::load_f32(voice, z->speaker, shape) || !zonos3_model_load(z->model, backbone, false) ||
        z->speaker.size() != z->model.hp.speaker_dim || !zac_load(z->decoder, decoder, false)) return nullptr;
    // Threads that sleep while they wait: spinning ones only make heat.
    ggml_threadpool_params params = ggml_threadpool_params_default(threads);
    params.poll = 0;
    if (!(z->pool = ggml_threadpool_new(&params))) return nullptr;
    for (ggml_backend_t b : {z->model.backend, z->decoder.backend}) {
        ggml_backend_cpu_set_n_threads(b, threads);
        ggml_backend_cpu_set_threadpool(b, z->pool);
    }
    return z.release();
} catch (const std::exception &) { return nullptr; }

void zonos_close(zonos_voice *z) { delete z; }

int zonos_speak(zonos_voice *z, const char *text, uint32_t seed, float max_seconds, zonos_part part, void *user) try {
    const zonos3_model &m = z->model;
    zonos3_prompt_options options;
    options.speaker_embedding = z->speaker.data();
    zonos3_prompt prompt;
    if (!zonos3_build_prompt(m, text, options, prompt)) return ZONOS_FAILED;

    const int books = (int) m.hp.n_codebooks, lead = prompt.prefill_frames;
    const float gain = zac_output_gain(z->decoder, -1);
    std::vector<int32_t> rows = zonos3_prefill_codes(m, prompt);
    size_t skip = (size_t) lead * zac_samples_per_frame(z->decoder); // the silence every take starts from
    zac_stream stream;
    bool failed = false, stopped = false, ending = false;

    auto hand_over = [&](std::vector<float> &pcm) {
        const size_t drop = std::min(skip, pcm.size());
        skip -= drop;
        if (pcm.size() == drop) return;
        for (size_t i = drop; i < pcm.size(); ++i) pcm[i] *= gain;
        zonos3_soft_limit(pcm.data() + drop, pcm.size() - drop);
        stopped = !part(user, pcm.data() + drop, (int) (pcm.size() - drop));
    };
    // A frame is whole once the row `books` - 1 after it is there. No row up to the one where the end
    // is first told can hold part of a frame past the end, so what is decoded here is always speech.
    auto on_row = [&](int, const int32_t *row, int) {
        rows.insert(rows.end(), row, row + books);
        ending = ending || std::find(row, row + books, (int32_t) m.hp.eoa_id) != row + books;
        const int have = (int) rows.size() / books, whole = have - (books - 1);
        const int chunk = stream.n_done <= lead ? 8 : 15; // half a second first, then one at a time
        if (!ending && whole >= stream.n_done + chunk) {
            std::vector<float> pcm;
            failed = !zac_stream_decode(z->decoder, stream, rows.data(), have, whole, pcm);
            if (!failed) hand_over(pcm);
        }
        // Nothing of the take has been used up here: `part` may take its time.
        return !failed && !stopped;
    };

    zonos3_sampling sampling;
    sampling.seed = seed;
    std::vector<int32_t> codes;
    int end = -1;
    const int limit = std::min((int) (max_seconds * ZONOS3_FRAME_RATE) + books, (int) m.hp.n_ctx_train - prompt.n_rows);
    if (zonos3_generate(m, prompt, limit, sampling, 1.0f, codes, end, true, nullptr, on_row) < 0 || failed) return ZONOS_FAILED;
    if (stopped) return ZONOS_STOPPED;

    const int have = (int) rows.size() / books, whole = std::min(end >= 0 ? end : have, have - (books - 1));
    std::vector<float> pcm;
    if ((whole > stream.n_done && !zac_stream_decode(z->decoder, stream, rows.data(), have, whole, pcm)) ||
        (stream.n_done > 0 && !zac_stream_flush(z->decoder, stream, pcm))) return ZONOS_FAILED;
    hand_over(pcm);
    return stopped ? ZONOS_STOPPED : end < 0 ? ZONOS_NO_END : ZONOS_DONE;
} catch (const std::exception &) { return ZONOS_FAILED; }
