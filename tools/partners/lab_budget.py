"""Every question of the labs is paid from the owner's real balance: on
26-12 about 9,500 of them cost $17 in two hours. The labs stop at a small
daily allowance; more needs the owner's word, given as LAB_QUESTIONS=N."""
import datetime
import fcntl
import os
import sys

DAILY = 60
PRICE = 0.0018      # measured 26-12: $16.88 for 9,548 questions
FILE = '/var/tmp/fyona-lab-questions'


def spend(count: int) -> None:
    allowed = int(os.environ.get('LAB_QUESTIONS') or DAILY)
    today = datetime.date.today().isoformat()
    with open(FILE, 'a+') as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0)
        used = sum(int(line.split()[1]) for line in f if line.startswith(today))
        if used + count > allowed:
            sys.exit(f'stopped: {count} questions (about ${count * PRICE:.2f}) + {used} already asked today '
                     f'is over the allowance of {allowed}. Ask the owner first.')
        f.write(f'{today} {count}\n')
    print(f'{count} questions, about ${count * PRICE:.2f}; {used + count} of {allowed} today', file=sys.stderr)
