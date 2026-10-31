#!/usr/bin/env python3
'''Check captured full-precision values against the page harness (not rounded tables).'''

import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
KEY = 'linde2015.ae|REML|Placebo'
REL_TOL = 1e-12


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_json(value):
    file = Path(value).resolve()
    require(file.is_relative_to(ROOT), f'Path outside project: {value}')
    with file.open(encoding='utf-8-sig') as handle:
        return json.load(handle)


def finite_number(value):
    return isinstance(value, (float, int)) and not isinstance(value, bool) and math.isfinite(value)


def main(args):
    require(len(args) == 2,
            'Usage: python figures/check_figure_values.py <page-state.json> <results/app-fixed.json>')
    state = read_json(args[0])
    harness = read_json(args[1])
    require(state.get('key', KEY) == KEY, 'Wrong page-state key')
    records = harness.get('records', harness)
    require(KEY in records, f'Missing harness record: {KEY}')
    record = records[KEY]
    require(record.get('class') == 'FIT', f'{KEY}: harness did not produce a FIT')
    actual = state.get('fit')
    expected = record.get('fit')
    require(isinstance(actual, dict) and isinstance(expected, dict), 'Missing page-state or harness fit')
    require(actual.get('ok') is not False and expected.get('ok') is not False, 'Fit reports failure')
    for label, fit in [('page', actual), ('harness', expected)]:
        require(fit.get('reference') == 'Placebo', f'{label}: reference is not Placebo')
        if 'method' in fit:
            require(fit['method'] == 'REML', f'{label}: method is not REML')
    if 'requested_method' in record:
        require(record['requested_method'] == 'REML', 'Harness requested method is not REML')

    failures = []
    checks = 0

    def compare(label, observed, reference):
        nonlocal checks
        checks += 1
        if not finite_number(observed) or not finite_number(reference):
            failures.append(f'{label}: non-finite or nonnumeric value {observed!r}, {reference!r}')
            return
        # Relative to the harness value; zero must match exactly (no absolute floor).
        difference = abs(observed - reference)
        if difference > REL_TOL * abs(reference):
            relative = difference / abs(reference) if reference else math.inf
            failures.append(f'{label}: page={observed:.17g}, harness={reference:.17g}, '
                            f'relative_error={relative:.6g}')

    compare('tau2', actual.get('tau2'), expected.get('tau2'))
    treatment_sets = []
    for name in ['gamma', 'beta_at_mean']:
        page_values = actual.get(name)
        harness_values = expected.get(name)
        require(isinstance(page_values, dict) and isinstance(harness_values, dict),
                f'Missing {name}')
        require(bool(harness_values), f'Empty harness {name}')
        require(set(page_values) == set(harness_values), f'{name}: treatment sets differ')
        treatment_sets.append(set(harness_values))
        for treatment in sorted(harness_values):
            observed = page_values[treatment]
            reference = harness_values[treatment]
            require(isinstance(observed, dict) and isinstance(reference, dict),
                    f'{name}.{treatment}: missing coefficient object')
            for field in ['estimate', 'se', 'ci_lo', 'ci_hi']:
                compare(f'{name}.{treatment}.{field}', observed.get(field), reference.get(field))
    require(treatment_sets[0] == treatment_sets[1], 'Gamma and beta treatment sets differ')
    # The harness also exposes normalised quantities under perTreatment.
    if 'tau2' in record:
        compare('record.tau2', actual.get('tau2'), record['tau2'])
    if 'perTreatment' in record:
        quantities = record['perTreatment']
        require(isinstance(quantities, dict) and set(quantities) == treatment_sets[0],
                'Normalised harness treatment set differs')
        for treatment in sorted(quantities):
            for page_name, record_name in [('gamma', 'gamma'), ('beta_at_mean', 'dbar')]:
                reference = quantities[treatment].get(record_name)
                require(isinstance(reference, dict), f'Missing {treatment}.{record_name}')
                for page_field, record_field in [('estimate', 'est'), ('se', 'se'),
                                                 ('ci_lo', 'ci_lo'), ('ci_hi', 'ci_hi')]:
                    compare(f'record.{treatment}.{record_name}.{record_field}',
                            actual[page_name][treatment].get(page_field), reference.get(record_field))
    for failure in failures:
        print('FAIL: ' + failure)
    passed = checks - len(failures)
    status = 'FAIL' if failures else 'PASS'
    print(f'{status}: {KEY}: {passed}/{checks} values within {REL_TOL:g} relative tolerance')
    return 1 if failures else 0


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
