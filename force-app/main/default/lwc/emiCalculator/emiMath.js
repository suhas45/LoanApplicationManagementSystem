/**
 * LAMS-034: the EMI formula, the same as Loan_Application__c.EMI__c (BRD §10.6).
 *   r = annualRate / 12 / 100, n = months
 *   r = 0  -> P / n
 *   else   -> P * r * (1 + r)^n / ((1 + r)^n - 1)
 * Rounded to ₹1 (Math.round, like ROUND(…, 0) in the formula field).
 * Returns null when principal or months is missing or <= 0, or the rate is missing or negative (0 is allowed).
 * Pure function: no Salesforce imports, so Jest and other components (emiSchedule, callbackRequest) can reuse it.
 */
export function calculateEmi(principal, annualRate, months) {
    const p = toNumber(principal);
    const n = toNumber(months);
    const rate = toNumber(annualRate);
    if (p === null || n === null || rate === null || p <= 0 || n <= 0 || rate < 0) {
        return null;
    }
    if (rate === 0) {
        return Math.round(p / n);
    }
    const r = rate / 12 / 100;
    const growth = Math.pow(1 + r, n);
    return Math.round((p * r * growth) / (growth - 1));
}

/** Total paid over the loan and the interest part of it; null when the EMI can't be calculated. */
export function totals(principal, annualRate, months) {
    const emi = calculateEmi(principal, annualRate, months);
    if (emi === null) {
        return null;
    }
    const payable = emi * toNumber(months);
    return { emi, payable, interest: payable - toNumber(principal) };
}

function toNumber(value) {
    if (value === null || value === undefined || value === '') {
        return null;
    }
    const n = Number(value);
    return Number.isFinite(n) ? n : null;
}
