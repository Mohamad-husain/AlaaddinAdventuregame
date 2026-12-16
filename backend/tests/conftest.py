"""Shared test setup: the whole backend test run is cut off from the internet.

Any attempt to open a socket to a non-loopback address fails the test immediately, which
proves the service and its tests never contact a cloud service (and that the real-Whisper
opt-in tests load the cached model offline).
"""

import ipaddress
import socket

import pytest

_real_connect = socket.socket.connect
_real_create_connection = socket.create_connection
_real_getaddrinfo = socket.getaddrinfo


class ExternalNetworkBlocked(RuntimeError):
    pass


def _is_local(host) -> bool:
    if host in ("localhost", "testserver", "testclient"):
        return True
    try:
        return ipaddress.ip_address(str(host).strip("[]")).is_loopback
    except ValueError:
        return False


def _guard_connect(self, address):
    host = address[0] if isinstance(address, tuple) else address
    if isinstance(host, str) and not _is_local(host) and self.family in (socket.AF_INET, socket.AF_INET6):
        raise ExternalNetworkBlocked(f"test tried to reach {host!r}")
    return _real_connect(self, address)


def _guard_create_connection(address, *args, **kwargs):
    if not _is_local(address[0]):
        raise ExternalNetworkBlocked(f"test tried to reach {address[0]!r}")
    return _real_create_connection(address, *args, **kwargs)


def _guard_getaddrinfo(host, *args, **kwargs):
    if host is not None and not _is_local(host if isinstance(host, str) else host.decode()):
        raise ExternalNetworkBlocked(f"test tried to resolve {host!r}")
    return _real_getaddrinfo(host, *args, **kwargs)


@pytest.fixture(autouse=True, scope="session")
def no_external_network():
    socket.socket.connect = _guard_connect
    socket.create_connection = _guard_create_connection
    socket.getaddrinfo = _guard_getaddrinfo
    try:
        yield
    finally:
        socket.socket.connect = _real_connect
        socket.create_connection = _real_create_connection
        socket.getaddrinfo = _real_getaddrinfo
