#!/usr/bin/env python3
"""Encén o apaga els connectors DRM actius (pantalla local de la Raspberry Pi).

Ús: display-power.py on|off

Recorre tots els /dev/dri/card* i, per a cada connector connectat que tingui la
propietat DPMS, hi escriu On (0) o Off (3). Si no hi ha cap pantalla connectada
no fa res i surt amb èxit.
"""
import ctypes
import glob
import os
import sys


class drmModeRes(ctypes.Structure):
    _fields_ = [
        ("count_fbs", ctypes.c_int),
        ("fbs", ctypes.POINTER(ctypes.c_uint32)),
        ("count_crtcs", ctypes.c_int),
        ("crtcs", ctypes.POINTER(ctypes.c_uint32)),
        ("count_connectors", ctypes.c_int),
        ("connectors", ctypes.POINTER(ctypes.c_uint32)),
        ("count_encoders", ctypes.c_int),
        ("encoders", ctypes.POINTER(ctypes.c_uint32)),
        ("min_width", ctypes.c_uint32),
        ("max_width", ctypes.c_uint32),
        ("min_height", ctypes.c_uint32),
        ("max_height", ctypes.c_uint32),
    ]


class drmModeConnector(ctypes.Structure):
    _fields_ = [
        ("connector_id", ctypes.c_uint32),
        ("encoder_id", ctypes.c_uint32),
        ("connector_type", ctypes.c_uint32),
        ("connector_type_id", ctypes.c_uint32),
        ("connection", ctypes.c_int),
        ("mmWidth", ctypes.c_uint32),
        ("mmHeight", ctypes.c_uint32),
        ("subpixel", ctypes.c_uint32),
        ("count_modes", ctypes.c_int),
        ("modes", ctypes.c_void_p),
        ("count_props", ctypes.c_int),
        ("props", ctypes.POINTER(ctypes.c_uint32)),
        ("count_encoders", ctypes.c_int),
        ("encoders", ctypes.POINTER(ctypes.c_uint32)),
    ]


class drmModeProperty(ctypes.Structure):
    _fields_ = [
        ("prop_id", ctypes.c_uint32),
        ("flags", ctypes.c_uint32),
        ("name", ctypes.c_char * 32),
        ("count_values", ctypes.c_int),
        ("values", ctypes.POINTER(ctypes.c_uint64)),
        ("count_enums", ctypes.c_int),
        ("enums", ctypes.c_void_p),
        ("count_blobs", ctypes.c_int),
        ("blob_ids", ctypes.POINTER(ctypes.c_uint32)),
    ]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in ("on", "off"):
        print(f"Ús: {sys.argv[0]} on|off", file=sys.stderr)
        return 2
    want = 0 if sys.argv[1] == "on" else 3  # DRM_MODE_DPMS_ON / DRM_MODE_DPMS_OFF

    lib = ctypes.CDLL("libdrm.so.2", use_errno=True)
    lib.drmModeGetResources.argtypes = [ctypes.c_int]
    lib.drmModeGetResources.restype = ctypes.POINTER(drmModeRes)
    lib.drmModeFreeResources.argtypes = [ctypes.POINTER(drmModeRes)]
    lib.drmModeGetConnector.argtypes = [ctypes.c_int, ctypes.c_uint32]
    lib.drmModeGetConnector.restype = ctypes.POINTER(drmModeConnector)
    lib.drmModeFreeConnector.argtypes = [ctypes.POINTER(drmModeConnector)]
    lib.drmModeGetProperty.argtypes = [ctypes.c_int, ctypes.c_uint32]
    lib.drmModeGetProperty.restype = ctypes.POINTER(drmModeProperty)
    lib.drmModeFreeProperty.argtypes = [ctypes.POINTER(drmModeProperty)]
    lib.drmModeConnectorSetProperty.argtypes = [
        ctypes.c_int,
        ctypes.c_uint32,
        ctypes.c_uint32,
        ctypes.c_uint64,
    ]
    lib.drmModeConnectorSetProperty.restype = ctypes.c_int

    for node in sorted(glob.glob("/dev/dri/card*")):
        try:
            fd = os.open(node, os.O_RDWR | os.O_CLOEXEC)
        except OSError:
            continue
        try:
            res = lib.drmModeGetResources(fd)
            if not res:
                continue
            try:
                for i in range(res.contents.count_connectors):
                    cid = res.contents.connectors[i]
                    conn = lib.drmModeGetConnector(fd, cid)
                    if not conn:
                        continue
                    try:
                        if conn.contents.connection != 1:  # DRM_MODE_CONNECTED
                            continue
                        dpms_id = None
                        for j in range(conn.contents.count_props):
                            pid = conn.contents.props[j]
                            prop = lib.drmModeGetProperty(fd, pid)
                            if not prop:
                                continue
                            try:
                                if prop.contents.name == b"DPMS":
                                    dpms_id = pid
                                    break
                            finally:
                                lib.drmModeFreeProperty(prop)
                        if dpms_id is not None:
                            lib.drmModeConnectorSetProperty(fd, cid, dpms_id, want)
                    finally:
                        lib.drmModeFreeConnector(conn)
            finally:
                lib.drmModeFreeResources(res)
        finally:
            os.close(fd)
    return 0


if __name__ == "__main__":
    sys.exit(main())
