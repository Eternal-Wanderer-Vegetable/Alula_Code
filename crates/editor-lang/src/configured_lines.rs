use serde::Deserialize;

pub const MAX_CONFIGURED_LINES: usize = 4096;
// Fold classifications are compact. Two pages fit the 128 KiB wire budget
// even at the maximum column width and flag value.
const MAX_FOLD_LINES: usize = 2 * MAX_CONFIGURED_LINES;
const MAX_INDENT_COLUMNS: usize = 409_600;
const INCREASE: u8 = 1;
const DECREASE: u8 = 2;
const NEXT: u8 = 4;
const IGNORE: u8 = 8;
const MARKER_START: u8 = 16;
const MARKER_END: u8 = 32;
const BLANK: u8 = 64;
const STARTS_IN_STRING: u8 = 128;

#[derive(Deserialize)]
#[serde(
    tag = "kind",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum ConfiguredLinePlan {
    Reindent { indent_size: usize },
    Folding { off_side: bool },
}

/// Classifications from a bounded snapshot. Each pair is a visible indent
/// width and a bitset of the corresponding language rule matches.
pub fn plan_configured_lines(
    lines: &[(usize, u8)],
    operation: ConfiguredLinePlan,
) -> Option<Vec<[usize; 2]>> {
    let limit = match operation {
        ConfiguredLinePlan::Folding { .. } => MAX_FOLD_LINES,
        ConfiguredLinePlan::Reindent { .. } => MAX_CONFIGURED_LINES,
    };
    if lines.len() > limit || lines.iter().any(|&(column, _)| column > MAX_INDENT_COLUMNS) {
        return None;
    }
    match operation {
        ConfiguredLinePlan::Reindent { indent_size } if (1..=100).contains(&indent_size) => {
            Some(reindent(lines, indent_size))
        }
        ConfiguredLinePlan::Reindent { .. } => None,
        ConfiguredLinePlan::Folding { off_side } => Some(fold(lines, off_side)),
    }
}

fn reindent(lines: &[(usize, u8)], step: usize) -> Vec<[usize; 2]> {
    let Some(first) = lines.iter().position(|&(_, flags)| flags & IGNORE == 0) else {
        return Vec::new();
    };
    let shift = |column: usize| ((column / step + 1) * step).min(MAX_INDENT_COLUMNS);
    let unshift = |column: usize| column.saturating_sub(1) / step * step;
    let (mut base, flags) = lines[first];
    let mut next = base;
    if flags & INCREASE != 0 {
        base = shift(base);
        next = base;
    } else if flags & NEXT != 0 {
        next = shift(next);
    }
    let mut plan = Vec::new();
    for (index, &(column, flags)) in lines.iter().enumerate().skip(first + 1) {
        if flags & STARTS_IN_STRING != 0 {
            continue;
        }
        if flags & DECREASE != 0 {
            base = unshift(base);
            next = unshift(next);
        }
        if column != next {
            plan.push([index, next]);
        }
        if flags & IGNORE != 0 {
            continue;
        }
        next = if flags & INCREASE != 0 {
            base = shift(base);
            base
        } else if flags & NEXT != 0 {
            shift(next)
        } else {
            base
        };
    }
    plan
}

struct Region {
    indent: isize,
    line: usize,
    end_above: usize,
}

fn fold(lines: &[(usize, u8)], off_side: bool) -> Vec<[usize; 2]> {
    let mut regions = vec![Region {
        indent: -1,
        line: lines.len(),
        end_above: lines.len(),
    }];
    let mut ranges = Vec::new();
    for (line, &(column, flags)) in lines.iter().enumerate().rev() {
        let indent = column as isize;
        if flags & BLANK != 0 {
            if off_side {
                regions.last_mut().unwrap().end_above = line;
            }
            continue;
        }
        if flags & MARKER_START != 0 {
            if let Some(index) = regions.iter().rposition(|region| region.indent == -2) {
                let end = regions[index].line;
                ranges.push([line, end]);
                regions.truncate(index);
                regions.push(Region {
                    indent,
                    line,
                    end_above: line,
                });
                continue;
            }
        } else if flags & MARKER_END != 0 {
            regions.push(Region {
                indent: -2,
                line,
                end_above: line,
            });
            continue;
        }
        if regions.last().unwrap().indent > indent {
            while regions.last().unwrap().indent > indent {
                regions.pop();
            }
            let end = regions.last().unwrap().end_above.saturating_sub(1);
            if end > line {
                ranges.push([line, end]);
            }
        }
        let previous = regions.last_mut().unwrap();
        if previous.indent == indent {
            previous.end_above = line;
        } else {
            regions.push(Region {
                indent,
                line,
                end_above: line,
            });
        }
    }
    ranges.reverse();
    ranges
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn indent_rules_handle_nested_opens_and_temporary_indentation() {
        let lines = [
            (0, INCREASE),
            (0, NEXT),
            (0, 0),
            (0, STARTS_IN_STRING),
            (0, INCREASE),
            (0, 0),
            (6, DECREASE),
            (2, DECREASE),
        ];
        assert_eq!(
            reindent(&lines, 2),
            [[1, 2], [2, 4], [4, 2], [5, 4], [6, 2], [7, 0]]
        );
    }

    #[test]
    fn fold_preserves_region_ends_and_offside_blanks() {
        let region = [(0, MARKER_START), (0, 0), (0, MARKER_END), (0, 0)];
        assert_eq!(fold(&region, false), [[0, 2]]);
        let block = [(0, 0), (2, 0), (0, BLANK), (0, 0)];
        assert_eq!(fold(&block, false), [[0, 2]]);
        assert_eq!(fold(&block, true), [[0, 1]]);
        let mut large = vec![(2, 0); MAX_FOLD_LINES];
        large[0] = (0, 0);
        assert_eq!(
            plan_configured_lines(&large, ConfiguredLinePlan::Folding { off_side: false }),
            Some(vec![[0, MAX_FOLD_LINES - 1]]),
        );
        assert!(
            plan_configured_lines(&large, ConfiguredLinePlan::Reindent { indent_size: 2 })
                .is_none()
        );
        large.push((2, 0));
        assert!(
            plan_configured_lines(&large, ConfiguredLinePlan::Folding { off_side: false },)
                .is_none()
        );
    }
}
