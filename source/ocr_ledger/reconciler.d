module ocr_ledger.reconciler;

import std.algorithm : map, sum;
import std.conv : to;
import std.math : abs;
import std.string : strip, replace;

/// Represents a single normalized EOB claim service line extracted from OCR.
struct EobServiceLine {
    string claimId;
    string cptCode;
    double billedCents;
    double allowedCents;
    double planPaidCents;
    double patientResponsibilityCents;
    double contractualAdjustmentCents;
}

/// Result of deterministic row-level balance validation.
struct LineAuditResult {
    string claimId;
    string cptCode;
    bool balanced;
    double varianceCents;
}

/// Parses a currency string with OCR noise (commas, currency glyphs, parenthesized negatives).
double parseCurrencyToCents(string raw) @safe pure {
    string s = raw.strip()
        .replace("$", "")
        .replace(",", "")
        .replace(" ", "");
    if (s.length == 0 || s == "-") {
        return 0.0;
    }
    bool negative = false;
    if (s[0] == '(' && s[$ - 1] == ')') {
        negative = true;
        s = s[1 .. $ - 1];
    } else if (s[0] == '-') {
        negative = true;
        s = s[1 .. $];
    }
    double dollars = to!double(s);
    double cents = dollars * 100.0;
    return negative ? -cents : cents;
}

/// Verifies Billed = PlanPaid + PatientResponsibility + ContractualAdjustment within tolerance.
LineAuditResult verifyServiceLine(const EobServiceLine line, double toleranceCents = 1.0) @safe pure nothrow {
    double accounted = line.planPaidCents + line.patientResponsibilityCents + line.contractualAdjustmentCents;
    double diff = line.billedCents - accounted;
    return LineAuditResult(
        line.claimId,
        line.cptCode,
        abs(diff) <= toleranceCents,
        diff
    );
}

/// Verifies batch-level sum against footer check/EFT total printed on the EOB summary page.
bool verifyBatchRemittance(const EobServiceLine[] lines, double printedPaidTotalCents, double toleranceCents = 1.0) @safe pure nothrow {
    double computed = 0.0;
    foreach (l; lines) {
        computed += l.planPaidCents;
    }
    return abs(computed - printedPaidTotalCents) <= toleranceCents;
}

unittest {
    assert(abs(parseCurrencyToCents("$1,245.50") - 124550.0) < 0.01);
    assert(abs(parseCurrencyToCents("($45.00)") - (-4500.0)) < 0.01);

    auto line = EobServiceLine("CLM-2026-001", "99213", 25000.0, 18000.0, 14400.0, 3600.0, 7000.0);
    auto res = verifyServiceLine(line);
    assert(res.balanced);
    assert(abs(res.varianceCents) < 0.01);
    assert(verifyBatchRemittance([line], 14400.0));
}
