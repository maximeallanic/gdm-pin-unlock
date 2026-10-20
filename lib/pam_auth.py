#!/usr/bin/env python3
"""One pam_authenticate() on a service read from a private folder, without root and without touching /etc/pam.d.

    python3 -I pam_auth.py CONFDIR SERVICE USER SECRET

Exit status: 0 on PAM_SUCCESS, 1 on any other PAM result, 2 if the stack asked for the secret more than once (GDM
shows a single field: a second prompt means the typed text was not passed along), 3 on a usage or library error.
The PAM result is printed.

pamtester can only open services of /etc/pam.d. Linux-PAM >= 1.4 has pam_start_confdir(), which reads the service and
everything it @includes from CONFDIR instead, so copies of the GDM stacks can be replayed as an ordinary user. Every
hidden or visible prompt is answered with SECRET, as GDM passes what was typed in its single field. The SECRET is only
ever a test value made up by the harness.
"""
import ctypes
import ctypes.util
import sys

PAM_PROMPT_ECHO_OFF = 1
PAM_PROMPT_ECHO_ON = 2


class PamMessage(ctypes.Structure):
    _fields_ = [('msg_style', ctypes.c_int), ('msg', ctypes.c_char_p)]


class PamResponse(ctypes.Structure):
    _fields_ = [('resp', ctypes.c_void_p), ('resp_retcode', ctypes.c_int)]


CONV_FUNC = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.POINTER(PamMessage)),
                             ctypes.POINTER(ctypes.POINTER(PamResponse)), ctypes.c_void_p)


class PamConv(ctypes.Structure):
    _fields_ = [('conv', CONV_FUNC), ('appdata_ptr', ctypes.c_void_p)]


def load_pam():
    name = ctypes.util.find_library('pam')
    if not name:
        raise OSError('libpam not found')
    pam = ctypes.CDLL(name)
    if not hasattr(pam, 'pam_start_confdir'):
        raise OSError('libpam has no pam_start_confdir(): Linux-PAM 1.4 or later is needed')
    pam.pam_start_confdir.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(PamConv), ctypes.c_char_p,
                                      ctypes.POINTER(ctypes.c_void_p)]
    pam.pam_authenticate.argtypes = [ctypes.c_void_p, ctypes.c_int]
    pam.pam_end.argtypes = [ctypes.c_void_p, ctypes.c_int]
    pam.pam_strerror.argtypes = [ctypes.c_void_p, ctypes.c_int]
    pam.pam_strerror.restype = ctypes.c_char_p
    return pam


def main(confdir, service, user, secret):
    libc = ctypes.CDLL(ctypes.util.find_library('c'))
    libc.calloc.restype = ctypes.c_void_p
    libc.calloc.argtypes = [ctypes.c_size_t, ctypes.c_size_t]
    libc.strdup.restype = ctypes.c_void_p
    libc.strdup.argtypes = [ctypes.c_char_p]
    try:
        pam = load_pam()
    except OSError as err:
        print(f'pam_auth.py: {err}', file=sys.stderr)
        return 3
    prompts = 0

    @CONV_FUNC
    def conv(n, msgs, resp, _data):
        nonlocal prompts
        # libpam frees the array and every answer: they must come from malloc, not from Python.
        answers = ctypes.cast(libc.calloc(n, ctypes.sizeof(PamResponse)), ctypes.POINTER(PamResponse))
        for i in range(n):
            if msgs[i].contents.msg_style in (PAM_PROMPT_ECHO_OFF, PAM_PROMPT_ECHO_ON):
                prompts += 1
                answers[i].resp = libc.strdup(secret.encode())
        resp[0] = answers
        return 0

    handle = ctypes.c_void_p()
    talk = PamConv(conv, None)
    rc = pam.pam_start_confdir(service.encode(), user.encode(), ctypes.byref(talk), confdir.encode(),
                               ctypes.byref(handle))
    if rc != 0:
        print(f'pam_start_confdir failed: {rc}', file=sys.stderr)
        return 3
    rc = pam.pam_authenticate(handle, 0)
    print(pam.pam_strerror(handle, rc).decode())
    pam.pam_end(handle, rc)
    if prompts > 1:
        print(f'asked {prompts} times for the secret', file=sys.stderr)
        return 2
    return 0 if rc == 0 else 1


if __name__ == '__main__':
    if len(sys.argv) != 5:
        print(__doc__, file=sys.stderr)
        sys.exit(3)
    sys.exit(main(*sys.argv[1:]))
