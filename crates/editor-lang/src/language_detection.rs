//! Inference for the pinned @vscode/vscode-languagedetection 1.0.23 graph.
//! The shard stays quantized. Only the active rows and layers are evaluated.

use std::borrow::Cow;

pub const DETECTION_SAMPLE_UTF16: usize = 10_000;
pub const DETECTION_MIN_UTF16: usize = 20;
pub const DETECTION_WEIGHTS_BYTES: usize = 715_908;

const EMBEDDING: usize = 70;
const LABELS: usize = 54;
const BUCKETS: u64 = 5_000;
const LABEL_BYTES: usize = 392;
const THRESHOLD: f64 = 0.2;

// Offsets and affine quantization from model.json's weightsManifest.
// Each tuple gives the byte offset, minimum, and scale of one uint8 tensor.
type Quantization = (usize, f64, f64);
const EMBEDDING_WEIGHTS: Quantization = (436, -0.23829841794920903, 0.0018763654956630632);
const HIDDEN_0: Quantization = (350504, -0.10249130375245037, 0.0008070181397830738);
const HIDDEN_0_BIAS: Quantization = (386344, -0.021031223785351303, 0.00020029736938429813);
const HIDDEN_1: Quantization = (386856, -0.10604567843324998, 0.000841632368517857);
const HIDDEN_1_BIAS: Quantization = (403240, -0.022284538547197977, 0.00032771380216467614);
const LOGITS: Quantization = (403272, -0.27378906011581416, 0.002172929048538208);
const LOGITS_BIAS: Quantization = (405000, -0.11504998528489879, 0.0009508263246685851);
const LINEAR: Quantization = (405086, -0.3894611456814934, 0.003933950966479732);
const LINEAR_BIAS: Quantization = (675210, -0.5752425799182816, 0.004754070908415551);

fn quantized_values((_, min, scale): Quantization) -> [f32; 256] {
    std::array::from_fn(|index| (index as f64 * scale + min) as f32)
}

fn row<const WIDTH: usize>(shard: &[u8], (offset, _, _): Quantization, index: usize) -> &[u8] {
    let start = offset + WIDTH * index;
    &shard[start..start + WIDTH]
}

fn add_row<const WIDTH: usize>(output: &mut [f32; WIDTH], row: &[u8], values: &[f32; 256]) {
    for (sum, &entry) in output.iter_mut().zip(row) {
        *sum += values[usize::from(entry)];
    }
}

fn dense<const OUT: usize>(
    shard: &[u8],
    input: &[f32],
    weights: Quantization,
    bias: Quantization,
) -> [f32; OUT] {
    let values = quantized_values(weights);
    let mut output = [0.0; OUT];
    for (index, input) in input.iter().enumerate() {
        for (sum, &entry) in output.iter_mut().zip(row::<OUT>(shard, weights, index)) {
            *sum += input * values[usize::from(entry)];
        }
    }
    add_row(
        &mut output,
        row::<OUT>(shard, bias, 0),
        &quantized_values(bias),
    );
    output
}

fn shift_mix(value: u64) -> u64 {
    value ^ (value >> 47)
}

fn bigram_bucket(left: u8, right: u8) -> usize {
    const K0: u64 = 0xc3a5c85c97cb3127;
    const K2: u64 = 0x9ae16a3b2f90404f;
    // StringSplit produces one token per UTF-8 byte. TFJS decodes each token
    // separately before StringNGrams, so non-ASCII bytes become U+FFFD.
    let hash = if left.is_ascii() && right.is_ascii() {
        let y = u64::from(left) + (u64::from(b' ') << 8);
        let z = 3 + (u64::from(right) << 2);
        shift_mix(y.wrapping_mul(K2) ^ z.wrapping_mul(K0)).wrapping_mul(K2)
    } else {
        let mut bytes = [0u8; 7];
        let mut end = 0;
        for token in [left, b' ', right] {
            if token.is_ascii() {
                bytes[end] = token;
                end += 1;
            } else {
                bytes[end..end + 3].copy_from_slice("�".as_bytes());
                end += 3;
            }
        }
        let multiplier = K2 + 2 * end as u64;
        let first = u64::from(u32::from_le_bytes(bytes[..4].try_into().unwrap()));
        let last = u64::from(u32::from_le_bytes(bytes[end - 4..end].try_into().unwrap()));
        let a = shift_mix(((end as u64 + (first << 3)) ^ last).wrapping_mul(multiplier));
        shift_mix((last ^ a).wrapping_mul(multiplier)).wrapping_mul(multiplier)
    };
    (hash % BUCKETS) as usize
}

fn label_names(shard: &[u8]) -> Option<[&str; LABELS]> {
    let mut rest = &shard[..LABEL_BYTES];
    let mut labels = [""; LABELS];
    for label in &mut labels {
        let (length, tail) = rest.split_at_checked(4)?;
        let length = u32::from_le_bytes(length.try_into().ok()?) as usize;
        let (name, tail) = tail.split_at_checked(length)?;
        let name = std::str::from_utf8(name).ok()?;
        if name.is_empty() || !name.bytes().all(|b| b.is_ascii_alphanumeric()) {
            return None;
        }
        *label = name;
        rest = tail;
    }
    rest.is_empty().then_some(labels)
}

fn sample(text: &str) -> (Cow<'_, str>, usize) {
    let mut units = 0;
    for (offset, character) in text.char_indices() {
        if units == DETECTION_SAMPLE_UTF16 {
            return (Cow::Borrowed(&text[..offset]), units);
        }
        if units + character.len_utf16() > DETECTION_SAMPLE_UTF16 {
            // JavaScript substrings can end in a lone high surrogate. Its
            // UTF-8 conversion emits U+FFFD before the model splits bytes.
            let mut prefix = text[..offset].to_owned();
            prefix.push('�');
            return (Cow::Owned(prefix), DETECTION_SAMPLE_UTF16);
        }
        units += character.len_utf16();
    }
    (Cow::Borrowed(text), units)
}

fn model_scores<'a>(text: &str, shard: &'a [u8]) -> Option<Vec<(&'a str, f32)>> {
    let (text, units) = sample(text);
    if units < DETECTION_MIN_UTF16 || shard.len() != DETECTION_WEIGHTS_BYTES {
        return None;
    }
    let labels = label_names(shard)?;
    let bytes = text.replace("\r\n", "\n");
    let bigrams = bytes.as_bytes().windows(2);
    let count = bigrams.len() as f32;
    let embedding_values = quantized_values(EMBEDDING_WEIGHTS);
    let linear_values = quantized_values(LINEAR);
    let mut embedding = [0.0; EMBEDDING];
    let mut linear = [0.0; LABELS];
    for pair in bigrams {
        let bucket = bigram_bucket(pair[0], pair[1]);
        add_row(
            &mut embedding,
            row::<EMBEDDING>(shard, EMBEDDING_WEIGHTS, bucket),
            &embedding_values,
        );
        add_row(
            &mut linear,
            row::<LABELS>(shard, LINEAR, bucket),
            &linear_values,
        );
    }
    embedding.iter_mut().for_each(|value| *value /= count);
    add_row(
        &mut linear,
        row::<LABELS>(shard, LINEAR_BIAS, 0),
        &quantized_values(LINEAR_BIAS),
    );
    let hidden = dense::<512>(shard, &embedding, HIDDEN_0, HIDDEN_0_BIAS).map(|v| v.max(0.0));
    let hidden = dense::<32>(shard, &hidden, HIDDEN_1, HIDDEN_1_BIAS).map(|v| v.max(0.0));
    let logits = dense::<LABELS>(shard, &hidden, LOGITS, LOGITS_BIAS);
    for (value, logit) in linear.iter_mut().zip(logits) {
        *value += logit;
    }
    let max = linear.iter().copied().fold(f32::NEG_INFINITY, f32::max);
    let scores = linear.map(|value| (value - max).exp());
    let total = scores.iter().copied().map(f64::from).sum::<f64>() as f32;
    let mut results: Vec<_> = labels.into_iter().zip(scores.map(|v| v / total)).collect();
    results.sort_by(|left, right| right.1.total_cmp(&left.1));
    Some(results)
}

fn adjusted_confidence(id: &str, score: f32) -> f64 {
    f64::from(score)
        + match id {
            "js" | "html" | "json" | "ts" | "css" | "py" | "xml" | "php" => 0.05,
            "cpp" | "sh" | "java" | "cs" | "c" => 0.025,
            "bat" | "ini" | "makefile" | "sql" | "csv" | "toml" => -0.5,
            _ => 0.0,
        }
}

/// Return model IDs in the pinned worker's confidence order.
pub fn detect_local_languages<'a>(text: &str, shard: &'a [u8]) -> Vec<&'a str> {
    let Some(scores) = model_scores(text, shard) else {
        return Vec::new();
    };
    let mut ranked = scores.into_iter();
    let (first, raw) = ranked.next().expect("model has 54 labels");
    let mut previous = adjusted_confidence(first, raw);
    if f64::from(raw) < THRESHOLD || previous < THRESHOLD {
        return Vec::new();
    }
    let mut possible = vec![first];
    let mut accepted = Vec::new();
    for (id, raw) in ranked {
        let score = adjusted_confidence(id, raw);
        if previous - score >= THRESHOLD {
            accepted.append(&mut possible);
        }
        if score <= THRESHOLD {
            break;
        }
        possible.push(id);
        previous = score;
    }
    accepted
}

#[cfg(test)]
mod tests {
    use super::*;

    const SHARD: &[u8] =
        include_bytes!("../../../app/assets/language_detection/group1-shard1of1.bin");

    #[test]
    fn model_candidates_and_raw_confidence_match_pinned_worker() {
        let fixture: serde_json::Value = serde_json::from_str(include_str!(
            "../../../tools/vscode-parity/fixtures/lng-04/detection.json"
        ))
        .unwrap();
        for row in fixture["rows"].as_array().unwrap() {
            let text = row["sample"]
                .as_str()
                .unwrap()
                .repeat(row["repeat"].as_u64().unwrap() as usize)
                + row["suffix"].as_str().unwrap();
            let name = row["name"].as_str().unwrap();
            let expected: Vec<&str> = row["candidates"]
                .as_array()
                .unwrap()
                .iter()
                .map(|value| value.as_str().unwrap())
                .collect();
            assert_eq!(detect_local_languages(&text, SHARD), expected, "{name}");
            let top = model_scores(&text, SHARD).map(|results| results[0]);
            if let Some((id, score)) = top {
                assert_eq!(id, row["rawTop"]["id"].as_str().unwrap(), "{name}");
                let expected_score = row["rawTop"]["confidence"].as_f64().unwrap();
                assert!(
                    (f64::from(score) - expected_score).abs() <= 0.0001,
                    "{name}: {score} vs. {expected_score}"
                );
            } else {
                assert!(row["rawTop"].is_null(), "{name}");
            }
        }
    }

    #[test]
    fn absent_and_truncated_weights_leave_no_candidates() {
        let text = "fn main() { println!(\"test\"); }";
        assert!(detect_local_languages(text, &[]).is_empty());
        assert!(detect_local_languages(text, &SHARD[..SHARD.len() - 1]).is_empty());
        let mut corrupted = SHARD.to_vec();
        corrupted[..4].fill(255);
        assert!(detect_local_languages(text, &corrupted).is_empty());
    }
}
