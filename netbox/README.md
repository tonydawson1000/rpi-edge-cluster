# netbox

NetBox-as-code (Ansible `netbox.netbox`): the intended state of the edge (site, devices, cables, VLAN 90 addressing).

- `netbox-rpi-edge.yml`: the playbook. IPs, names and roles come from `../addressing.yml`; it adds device types,
  roles, the `edge` k3s cluster, the Edimax (`edge-sw1`, unmanaged, so NetBox is its only record) and its cabling.
  Serials and MACs are added at Step 6–7.
- `inventory.yml`: localhost only (the playbook talks to the NetBox API).

Run from the repo root once NetBox exists:

```bash
pip install pynetbox
ansible-galaxy collection install netbox.netbox community.sops
export NETBOX_URL=https://netbox.lab.<your-domain> NETBOX_TOKEN=...   # token from Bitwarden
ansible-playbook -i netbox/inventory.yml netbox/netbox-rpi-edge.yml   # 2nd run: 0 changed
```

The base domain comes from `secrets/site.yaml` (SOPS, key `base_domain`), so the age key must be on the machine.
