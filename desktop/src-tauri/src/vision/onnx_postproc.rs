use std::collections::VecDeque;

#[derive(Debug, Clone, Copy)]
pub struct TextBox {
    pub x: u32,
    pub y: u32,
    pub w: u32,
    pub h: u32,
    pub score: f32,
}

/// Extracts dilated text boxes from a DBNet probability map (threshold > 0.30).
pub fn extract_text_boxes(
    prob_map: &[f32],
    map_w: usize,
    map_h: usize,
    orig_w: u32,
    orig_h: u32,
) -> Vec<TextBox> {
    let Some(total) = map_w.checked_mul(map_h) else { return Vec::new(); };
    if map_w == 0 || map_h == 0 || prob_map.len() < total {
        return Vec::new();
    }
    let mut visited = vec![false; map_w * map_h];
    let mut raw_boxes = Vec::new();
    let mut queue = VecDeque::new();
    let thresh = 0.28f32;

    for sy in 0..map_h {
        for sx in 0..map_w {
            let start = sy * map_w + sx;
            if visited[start] || prob_map[start] < thresh {
                continue;
            }
            visited[start] = true;
            queue.push_back((sx, sy));
            let (mut min_x, mut max_x, mut min_y, mut max_y) = (sx, sx, sy, sy);
            let (mut sum_p, mut cnt) = (0.0f32, 0u32);

            while let Some((cx, cy)) = queue.pop_front() {
                let p = prob_map[cy * map_w + cx];
                sum_p += p;
                cnt += 1;
                min_x = min_x.min(cx);
                max_x = max_x.max(cx);
                min_y = min_y.min(cy);
                max_y = max_y.max(cy);

                for (nx, ny) in neighbors4(cx, cy, map_w, map_h) {
                    let idx = ny * map_w + nx;
                    if !visited[idx] && prob_map[idx] >= thresh {
                        visited[idx] = true;
                        queue.push_back((nx, ny));
                    }
                }
            }

            let bw_m = (max_x - min_x + 1) as f32;
            let bh_m = (max_y - min_y + 1) as f32;
            if cnt < 6 || bw_m < 3.0 || bh_m < 3.0 {
                continue;
            }
            let mean_p = sum_p / cnt as f32;
            if mean_p < 0.42 {
                continue;
            }

            // DBNet shrink-map unclip expansion so full ascenders/descenders fit into rec crop
            let pad_x = (bh_m * 0.65).clamp(4.0, 22.0);
            let pad_y = (bh_m * 0.45).clamp(3.0, 14.0);
            let sx_ratio = orig_w as f32 / map_w as f32;
            let sy_ratio = orig_h as f32 / map_h as f32;

            let x0 = (((min_x as f32 - pad_x).max(0.0)) * sx_ratio).floor() as u32;
            let y0 = (((min_y as f32 - pad_y).max(0.0)) * sy_ratio).floor() as u32;
            let x1 = (((max_x as f32 + 1.0 + pad_x) * sx_ratio).ceil() as u32).min(orig_w);
            let y1 = (((max_y as f32 + 1.0 + pad_y) * sy_ratio).ceil() as u32).min(orig_h);
            let (bw, bh) = (x1.saturating_sub(x0), y1.saturating_sub(y0));
            if bw >= 8 && bh >= 8 {
                raw_boxes.push(TextBox { x: x0, y: y0, w: bw, h: bh, score: mean_p });
            }
        }
    }

    raw_boxes.sort_by(|a, b| a.y.cmp(&b.y).then(a.x.cmp(&b.x)));
    raw_boxes
}

fn neighbors4(x: usize, y: usize, w: usize, h: usize) -> impl Iterator<Item = (usize, usize)> {
    let mut arr = [(0usize, 0usize); 4];
    let mut len = 0;
    if x > 0 { arr[len] = (x - 1, y); len += 1; }
    if x + 1 < w { arr[len] = (x + 1, y); len += 1; }
    if y > 0 { arr[len] = (x, y - 1); len += 1; }
    if y + 1 < h { arr[len] = (x, y + 1); len += 1; }
    arr.into_iter().take(len)
}

/// Greedy CTC decoder for PaddleOCR Latin recognition models (blank = class 0).
pub fn ctc_greedy_decode(
    logits: &[f32],
    seq_len: usize,
    num_classes: usize,
    dict: &[String],
) -> (String, f32) {
    let Some(total) = seq_len.checked_mul(num_classes) else { return (String::new(), 0.0); };
    if seq_len == 0 || num_classes == 0 || logits.len() < total {
        return (String::new(), 0.0);
    }
    let mut out = String::new();
    let mut prev_idx = 0usize;
    let mut conf_sum = 0.0f32;
    let mut conf_cnt = 0u32;

    for t in 0..seq_len {
        let row = &logits[t * num_classes..(t + 1) * num_classes];
        let (mut best_i, mut best_v) = (0usize, f32::NEG_INFINITY);
        for (i, &v) in row.iter().enumerate() {
            if v > best_v {
                best_v = v;
                best_i = i;
            }
        }
        if best_i != 0 && best_i != prev_idx {
            if let Some(ch) = dict.get(best_i - 1) {
                out.push_str(ch);
            } else if best_i == dict.len() + 1 || best_i == num_classes - 1 {
                out.push(' ');
            }
            conf_sum += best_v.clamp(0.0, 1.0);
            conf_cnt += 1;
        }
        prev_idx = best_i;
    }
    let avg_conf = if conf_cnt > 0 { conf_sum / conf_cnt as f32 } else { 0.0 };
    (out.trim().to_string(), avg_conf)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_ctc_with_blank_and_duplicates() {
        let dict = vec!["A".into(), "B".into(), "4".into(), "-".into(), "1".into()];
        let num_classes = 7; // 0=blank, 1..5=dict, 6=space
        let seq = [3, 3, 0, 4, 5, 5];
        let mut logits = vec![0.0f32; seq.len() * num_classes];
        for (t, &cls) in seq.iter().enumerate() {
            logits[t * num_classes + cls] = 0.95;
        }
        let (text, conf) = ctc_greedy_decode(&logits, seq.len(), num_classes, &dict);
        assert_eq!(text, "4-1");
        assert!(conf > 0.9);
    }
}
