Fix every required finding in {{findings}}.
For interrogate reports, fix only retained findings. Leave dropped items alone.
Compare the reports and replies in {{logs}} for these findings against the current code. Skip unrelated logs. Address all occurrences of the same root cause. For a repeated failure use Poteto's Attack the Premise and Fix Root Causes principles before another edit.
For any measurements you take, record the compared revisions, workload, conditions, results and evidence path so final proof can reuse them.
Review your diff against each finding and the approved scope. Correct any regressions before handing it back.
Run the regression tests and affected checks. Give one line per finding with the evidence for the fix or disagreement.
{{repeat}}
