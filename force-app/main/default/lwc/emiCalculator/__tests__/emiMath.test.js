import { calculateEmi, totals } from '../emiMath';

describe('calculateEmi', () => {
    it('matches the AC-09 figure: 1,00,000 at 14% for 12 months is 8,979', () => {
        expect(calculateEmi(100000, 14, 12)).toBe(8979);
    });

    it('divides evenly when the rate is 0', () => {
        expect(calculateEmi(120000, 0, 12)).toBe(10000);
    });

    it('returns null when an input is missing', () => {
        expect(calculateEmi(null, 14, 12)).toBeNull();
        expect(calculateEmi(100000, undefined, 12)).toBeNull();
        expect(calculateEmi(100000, 14, '')).toBeNull();
    });

    it('returns null for zero or negative amount and tenure, and a negative rate', () => {
        expect(calculateEmi(0, 14, 12)).toBeNull();
        expect(calculateEmi(100000, 14, 0)).toBeNull();
        expect(calculateEmi(-5, 14, 12)).toBeNull();
        expect(calculateEmi(100000, -1, 12)).toBeNull();
    });

    it('accepts numbers typed as text, as form inputs give them', () => {
        expect(calculateEmi('100000', '14', '12')).toBe(8979);
        expect(calculateEmi('abc', 14, 12)).toBeNull();
    });

    it('handles a long home loan', () => {
        // 30,00,000 at 9% for 240 months
        expect(calculateEmi(3000000, 9, 240)).toBe(26992);
    });
});

describe('totals', () => {
    it('gives payable and interest from the rounded EMI', () => {
        expect(totals(100000, 14, 12)).toEqual({ emi: 8979, payable: 107748, interest: 7748 });
    });

    it('is null when the EMI is null', () => {
        expect(totals(null, 14, 12)).toBeNull();
    });
});
