/**
 * Heavier and lighter months (Lou, 29 Dec 2026): twelve percentages of a normal month that must average 100, so the year's
 * target stays the same. Kept apart from the screen so the sums can be checked on their own.
 */
export const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
export const MAX_PERCENT = 500;
const TOTAL = 1200;
const r1 = (n) => Math.round(n * 10) / 10;
const sum = (xs) => xs.reduce((a, b) => a + b, 0);

export const average = (xs) => sum(xs) / 12;
export const isBalanced = (xs) => Math.abs(sum(xs) - TOTAL) <= 0.6;
export const isValid = (xs) => xs.length === 12 && xs.every((v) => Number.isFinite(v) && v >= 0 && v <= MAX_PERCENT);

/**
 * Makes the twelve average 100. The months you typed are kept and the others share the difference evenly; when they can't
 * (every month typed, or it would take one below 0 or over the limit), all twelve are scaled together.
 */
export function balance(xs, typed) {
    const free = xs.map((v, i) => i).filter((i) => !typed.has(i));
    let out = xs.slice();
    const each = free.length ? (TOTAL - sum(xs)) / free.length : 0;
    if (free.length && free.every((i) => xs[i] + each >= 0 && xs[i] + each <= MAX_PERCENT)) {
        free.forEach((i) => { out[i] = r1(xs[i] + each); });
    } else {
        const total = sum(xs);
        if (total <= 0) { return MONTHS.map(() => 100); }
        out = xs.map((v) => r1(v * TOTAL / total));
    }
    // what rounding left over goes on the largest month that was not typed (or the largest of all)
    const pool = free.length ? free : out.map((v, i) => i);
    const big = pool.reduce((a, b) => (out[b] > out[a] ? b : a));
    out[big] = r1(out[big] + TOTAL - sum(out));
    return out;
}
