FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

SRC_URI += "file://hwrevision"

do_install:append() {
    install -m 0644 ${WORKDIR}/sources/hwrevision ${D}${sysconfdir}/hwrevision
}
