#!/bin/busybox sh
# PID 1 for the x86 KVM GPGPU instance.
/bin/busybox mount -t devtmpfs devtmpfs /dev 2>/dev/null
/bin/busybox mount -t proc proc /proc 2>/dev/null
/bin/busybox mount -t sysfs sysfs /sys 2>/dev/null
exec >/dev/ttyS0 2>&1 </dev/ttyS0

scenario=shell
for arg in $(/bin/busybox cat /proc/cmdline); do
    case "$arg" in
        rhetsim.scenario=*) scenario="${arg#*=}" ;;
    esac
done
echo "RHETSIM_INSTANCE_SCENARIO=$scenario"

/bin/busybox --install -s /bin 2>/dev/null
export PATH=/bin:/sbin:/usr/bin:/usr/sbin

finish() {
    sync
    echo "RHETSIM_INSTANCE_STATUS=$1"
    poweroff -f
    exit 0
}

case "$scenario" in
shell)
    echo RHETSIM_INSTANCE_SHELL
    echo "x86-kvm-gpgpu shell ($(uname -r))"
    /bin/busybox sleep 1
    if [ -c /dev/hvc0 ]; then
        exec </dev/hvc0 >/dev/hvc0 2>&1
    fi
    export PS1='x86-kvm-gpgpu # '
    if [ -x /bin/dash ]; then
        exec /bin/dash -i
    fi
    exec /bin/busybox sh
    ;;
boot)
    echo RHETSIM_INSTANCE_BOOT
    echo "x86-kvm-gpgpu boot ($(uname -r))"
    status=0
    if [ -b /dev/vda ]; then
        echo RHETSIM_INSTANCE_VDA_OK
    else
        echo RHETSIM_INSTANCE_VDA_MISSING
        status=1
    fi
    if [ -c /dev/hvc0 ]; then
        echo RHETSIM_INSTANCE_HVC0_OK
    else
        echo RHETSIM_INSTANCE_HVC0_MISSING
        status=1
    fi
    finish "$status"
    ;;
reboot)
    echo RHETSIM_INSTANCE_REBOOT
    /bin/busybox sync
    /bin/busybox reboot -f
    exit 0
    ;;
*)
    echo "unknown scenario '$scenario'; starting a shell"
    exec /bin/busybox sh
    ;;
esac
