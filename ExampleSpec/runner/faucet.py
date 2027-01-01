# Created by Ahmed Ragab
"""Gives back what a user of a run has left of the faucet's money. Everybody shares that faucet, and it runs dry.

It is never a case of the report: money that stayed is one line there, and no result changes."""

import maestro
from devices import DeviceError
from generate_flows import path_of

ASKS = {"send.fundWallet", "yield.fundWallet", "send.receiveTestnet"}
RETURN = "send.returnFunds"
# The app's reason when nothing is left that is worth its fee.
NOTHING = "No data to check"


def give_back(session, spec, sign_in=()):
    """Returns why money stayed, or None. The app knows what it got and from whom."""
    # A use case that failed can still have got some of what it asked for.
    if not any(record["useCaseID"] in ASKS for record in session.records):
        return None
    try:
        result = session.run([*sign_in, path_of(spec.use_cases[RETURN])])
    except (DeviceError, maestro.MaestroError) as error:
        return str(error).splitlines()[0]
    has_nothing = any(record["useCaseID"] == RETURN and (record.get("reason") or "").startswith(NOTHING) for record in result.records)
    return None if has_nothing else result.problem
