# ls -l /dev/kvm
shows /dev/kvm exists
# ip -br link
nic0's address: 84:47:09:90:3e:09
# ethtool nic0 | grep Wake-on
this is initially showed d instead of g, edited /etc/network/interfaces and after reboot it says g
# cat /etc/network/interfaces
shows 192.168.7.2/22 , gateway 192.168.4.1 and vmbr0, nic0 is the bridge port
# uptime after poweroff and unplugging power showed "up 0 min"
