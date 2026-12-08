# Pi-hole Setup

Part of Pi Home Server. Commands reference: Linux Terminal Cheat Sheet.
Written for Pi-hole **v6** (v5 commands noted where they differ).

## Part 0: How it works
Every time a device opens a website, it first asks a **DNS server**: "what's the IP for `youtube.com`?" Pi-hole becomes that DNS server for the whole network. Ad and tracker domains get the answer `0.0.0.0` (blocked); normal domains are passed on to a real DNS server (the **upstream**).

```
Phone ──"where is ads.example.com?"──► Pi-hole ──► on blocklist → 0.0.0.0 (blocked)
Phone ──"where is wikipedia.org?" ───► Pi-hole ──► upstream DNS ──► real IP ✅
```

- **If the Pi is off, every device loses internet** (names stop resolving). That's why the Pi needs a fixed IP. Emergency fix in Part 9.
- **DNS blocking can't block everything.** YouTube ads and many in-app ads come from the same domains as the real content. Pi-hole is great for trackers, banner ads, telemetry and malware domains.

## Recommended setup (my choices)
> [!tip] First
> **Settings → Teleporter → Export** and save to OneDrive before changing anything. That's your undo button.

### 1. Version: v6
`pihole version` on the Pi.
- **v6.x:** `pihole -up` for the latest point release.
- **v5.x:** `pihole -up` to upgrade (faster, built-in web server, compact blocklist format). Afterwards run `pihole setpassword` if logged out. Commands change: `-w` → `allow`, `-b` → `deny`.

### 2. Upstream DNS: Quad9 now, Unbound later
| Choice | Privacy | Speed | Effort |
|---|---|---|---|
| **Quad9** | Good: no IP logging, blocks malware | Fast | 1 min |
| **Unbound** (best) | Best: no single company sees lookups | First lookup slightly slower, then cached | ~20 min (Part 7) |
| Google / Cloudflare | OK | Fast | Not worth it over Quad9 |

**Set:** Settings → DNS → untick others → tick **Quad9 (filtered, DNSSEC)**, both IPv4 → Save. Do Unbound after a stable week.

### 3. Blocklists: default + ONE HaGeZi level
| Level | Blocks | Breakage | Pick if… |
|---|---|---|---|
| **HaGeZi Normal** | Ads, trackers, malware | Rare | Zero hassle / others in the house |
| **HaGeZi Pro** | + more tracking & telemetry | Occasional | Max blocking, fine allowing a domain now and then |

**Lists** (v5: Adlists) → paste one → Add → `pihole -g` (or Tools → Update Gravity):
```
Normal: https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/multi.txt
Pro:    https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt
TIF:    https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/tif.txt   (optional: phishing/malware, rarely breaks things)
```
- Check: dashboard "Domains on Lists" jumps from ~100k to several hundred thousand.
- These URLs need **v6**. On v5, swap `/adblock/` for `/domains/`.

### 4. Ethernet
Every lookup in the house goes through the Pi, so use a cable.
⚠️ `eth0` has a **different MAC** than `wlan0`: run `ip link show eth0 | grep ether` → update the router's DHCP reservation → reboot → confirm `hostname -I` shows the same IP.

### Extras (5 min each)
| What                            | Where                                                                                                                | Why                                                          |
| ------------------------------- | -------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| **Device names instead of IPs** | Settings → DNS → **Conditional forwarding**: network (e.g. `192.168.1.0/24`), router IP, local domain (`lan`/`home`) | Query log shows "my-phone" instead of `192.168.1.37` |
| **Friendly Pi name**            | Local DNS → DNS Records: `pi.home` → Pi's IP                                                                         | Open `http://pi.home/admin`                                  |
| **Plug IPv6 leak**              | Router IPv6/LAN settings                                                                                             | Some devices skip Pi-hole otherwise (Part 5)                 |
| **Stop browser bypass**         | Chrome/Edge → Privacy → Use secure DNS → **Off**                                                                     | Browser ignores Pi-hole otherwise                            |

**Leave default:** cache size, rate limiting, query-log retention.
**Skip:** 10+ blocklists, random regex rules, group management (only for per-device rules like kids/TV).

## Part 1: Get onto the Pi and check what's there
**1.1 Connect** (from Windows Terminal / WSL):
```bash
ssh <your-pi-user>@<pi-ip>
```
Don't know the IP? Router → connected devices → look for `raspberrypi` / `pihole`.

**1.2 Basics:**
```bash
uname -m            # should print aarch64 (64-bit OS)
hostname -I         # the Pi's IP; write the first one down
ip -br link         # eth0 = Ethernet, wlan0 = Wi-Fi
```
Use Ethernet if you can. Wi-Fi drops make the whole house "lose internet".

**1.3 Is Pi-hole already installed?**
```bash
pihole version
docker ps 2>/dev/null | grep -i pihole
```
| Result | Meaning | Go to |
|---|---|---|
| `pihole version` prints versions | Installed normally ✅ | Note Core version (v6/v5), skip to **Part 4** |
| `docker ps` shows a pihole container | Running in Docker | Ask Claude first; some commands differ |
| `command not found` + nothing in docker | Not installed | **Part 2** |

## Part 2: Prepare the Pi (fresh installs only)
**2.1 Update:**
```bash
sudo apt update && sudo apt full-upgrade -y
sudo reboot
```
`apt update` refreshes the package list, `full-upgrade` installs updates, and the reboot loads a new kernel.

**2.2 Fixed IP via the router (DHCP reservation).** Every device will be told "your DNS server is the Pi's IP"; if that IP changes, DNS breaks for everyone.
1. `ip link show eth0 | grep ether` → copy the `aa:bb:cc:dd:ee:ff` MAC address
2. Router admin (often `192.168.1.1` / `192.168.0.1`) → **DHCP reservation / Address reservation / Static lease** → add the MAC + the Pi's current IP
3. Reboot the Pi, confirm with `hostname -I`

## Part 3: Install Pi-hole
**3.1 Download, look, then run** (piping `curl | bash` runs code you've never seen):
```bash
curl -sSL https://install.pi-hole.net -o pihole-install.sh
less pihole-install.sh        # skim; q to quit
sudo bash pihole-install.sh
```

**3.2 Installer answers** (arrows, Space to select, Enter to confirm):
| Question | Choose | Why |
|---|---|---|
| Static IP warning | Continue | Reservation done in 2.2 |
| Interface | `eth0` (or `wlan0`) | Which network Pi-hole listens on |
| Upstream DNS | **Quad9 (filtered, DNSSEC)** | Private + blocks malware; switch to Unbound later (Part 7) |
| Blocklists | Yes (default) | Sane starting list |
| Web interface | Yes | Dashboard |
| Query logging | On | Needed to see blocks and troubleshoot |
| Privacy mode | **0 – show everything** | Home network; full detail helps learning |

**3.3 Set your password:**
```bash
pihole setpassword          # v5: pihole -a -p
```
**3.4 Dashboard:** `http://<pi-ip>/admin`

## Part 4: Test BEFORE switching the network
```bash
nslookup doubleclick.net <pi-ip>     # expect 0.0.0.0 → blocked ✅
nslookup wikipedia.org <pi-ip>       # expect real IPs → forwarding works ✅
```
`nslookup <name> <server>` asks *that* DNS server directly, so you can test before your PC uses it.
Both time out? Check the IP; on the Pi run `pihole status`.

## Part 5: Point the network at Pi-hole
### Option A: Router DNS setting (try first)
1. Router → **LAN / DHCP server** settings → **DNS server**
2. **Primary DNS = Pi's IP**
3. **Secondary empty** (or the Pi's IP again). Devices use the secondary whenever they like, so `8.8.8.8` there = ads leak.
4. Renew: Windows `ipconfig /release` → `ipconfig /renew` → `ipconfig /all` (check DNS Servers = Pi). Phones: Wi-Fi off/on.

> [!warning]
> Don't put the Pi in the router's **WAN / Internet** DNS field. Devices would still ask the router and Pi-hole would only see "the router" as the client.

### Option B: Pi-hole runs DHCP (router won't let you change DNS, e.g. Xfinity/AT&T)
1. Note router IP + current DHCP range (e.g. `192.168.1.100–200`)
2. Router → **DHCP off**
3. **Right away**: Pi-hole **Settings → DHCP** → enable, same range, Router (gateway) = router's IP → Save
   (Two DHCP servers fight; zero for a few minutes is fine, since devices keep their lease.)
4. Reconnect a device; `ipconfig /all` should show an IP + the Pi as DNS

### IPv6 leak check
Run `ipconfig /all`. An extra DNS server with colons (like `fe80::1`) = the router is handing out its own IPv6 DNS, so ads bypass Pi-hole.
**Fix:** router IPv6/LAN settings → turn off its IPv6 DNS ("RDNSS" / "DNS via RA"), or turn off IPv6 on the LAN.

## Part 6: Blocklists and fixing broken sites
**6.1** All lists merge into the **gravity** database. Rebuild after changes:
```bash
pihole -g
```
**6.2 Add ONE good list** (more lists = more breakage, little gain). **Lists/Adlists** → add → `pihole -g`:
```
https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/multi.txt
```
**6.3 When something breaks:** Query Log → filter by device IP → reproduce → find the red **blocked** entry →
```bash
pihole allow example-tracker.com        # v5: pihole -w
```
Common culprits: email click-tracking links, shopping redirects, smart-TV/app logins.

**6.4 Block something yourself:**
```bash
pihole deny annoying-site.com           # v5: pihole -b
```

## Part 7 (optional, ~20 min): Unbound, your own private resolver
Instead of Quad9 seeing every site you visit, the Pi asks the internet's root servers itself. The first lookup of a site is slightly slower; after that it's cached.
```bash
sudo apt install -y unbound dnsutils
sudo nano /etc/unbound/unbound.conf.d/pi-hole.conf
```
```yaml
server:
    verbosity: 0
    interface: 127.0.0.1
    port: 5335
    do-ip4: yes
    do-udp: yes
    do-tcp: yes
    do-ip6: no
    prefer-ip6: no
    harden-glue: yes
    harden-dnssec-stripped: yes
    use-caps-for-id: no
    edns-buffer-size: 1232
    prefetch: yes
    num-threads: 1
    so-rcvbuf: 1m
    private-address: 192.168.0.0/16
    private-address: 169.254.0.0/16
    private-address: 172.16.0.0/12
    private-address: 10.0.0.0/8
    private-address: fd00::/8
    private-address: fe80::/10
```
- `127.0.0.1` + port `5335`: only Pi-hole (same Pi) can use it, with no clash on port 53
- `harden-dnssec-stripped`: rejects tampered answers (DNSSEC)
- `prefetch`: refreshes popular names before they expire
- `private-address`: blocks *DNS rebinding* attacks against your home network

Bookworm fix + restart:
```bash
sudo systemctl disable --now unbound-resolvconf.service 2>/dev/null
sudo sed -Ei 's/^unbound_conf=/#unbound_conf=/' /etc/resolvconf.conf 2>/dev/null
sudo rm -f /etc/unbound/unbound.conf.d/resolvconf_resolvers.conf
sudo systemctl restart unbound
```
Test:
```bash
dig pi-hole.net @127.0.0.1 -p 5335            # NOERROR + IP ✅
dig fail01.dnssec.works @127.0.0.1 -p 5335    # SERVFAIL ✅ (bad signature rejected)
dig dnssec.works @127.0.0.1 -p 5335           # NOERROR ✅
```
Switch over: Pi-hole **Settings → DNS** → untick Quad9 → custom upstream `127.0.0.1#5335` → Save. Leave Pi-hole's own DNSSEC off (Unbound does it).

## Part 8: Ad-blocking away from home (Tailscale)
1. On the Pi: `sudo tailscale set --accept-dns=false` (prevents a DNS loop; `set` changes only this option, `up` can reset others) ✓ done 2026-12-04
2. Pi-hole **Settings → DNS → Interface settings → "Permit all origins"** (Tailscale devices use `100.x` addresses)
   ⚠️ Safe **only because port 53 is never forwarded on the router**.
   ✓ Checked 2026-12-04 with canyouseeme.org (from home, auto-filled public IP): ports 53, 80, 443 all **closed**.
3. Tailscale admin → **DNS** → add the Pi's Tailscale IP (`tailscale ip -4`) as nameserver → **Override local DNS**
4. Test: phone on mobile data + Tailscale on → browse → look for its `100.x` address in the Query Log

## Part 9: Keeping it healthy
| Task                | Command / place                                       | How often                |
| ------------------- | ----------------------------------------------------- | ------------------------ |
| Update Pi-hole      | `pihole -up`                                          | Monthly                  |
| Update OS           | `sudo apt update && sudo apt full-upgrade -y`         | Monthly                  |
| Refresh lists       | automatic weekly (or `pihole -g`)                     | —                        |
| Health check        | `pihole status`                                       | When something feels off |
| **Backup settings** | **Settings → Teleporter → Export** → save to OneDrive | After big changes        |

### Emergency: "the internet is down!"
1. `ping 8.8.8.8` works but sites don't load → it's DNS
2. `pihole restartdns` or reboot the Pi
3. Get the house online now: router DNS back to automatic, then fix the Pi calmly

### Common gotchas
| Symptom | Cause | Fix |
|---|---|---|
| Ads still in Chrome/Edge | Browser "Secure DNS" bypasses Pi-hole | Privacy settings → Use secure DNS → **Off** |
| Android bypasses Pi-hole | **Private DNS** set | Settings → Network → Private DNS → **Off/Automatic** |
| Dashboard shows one client | Pi IP in router's WAN DNS | Move to LAN/DHCP DNS (Part 5A) |
| YouTube ads still play | Same domains as videos | Expected; use uBlock Origin in the browser |
| App won't log in | Needed domain blocked | Query Log → red entry → `pihole allow` |

## Learning tips
- Watch the **Query Log live for 10 minutes** while using your phone. You'll see how much devices "phone home".
- Master 3 commands: `nslookup` (who answers), `dig` (full details), `ipconfig /all` (what your PC uses).
- Log your choices in today's Daily note: router model, where its DNS setting is, Option A or B, the Pi's IP.

## Checklist
- [x] Part 1: checked what's installed (version: v6)
- [x] Part 2: OS updated, DHCP reservation set
- [x] Part 3: installed, password set, dashboard opens
- [x] Part 4: `nslookup` tests pass
- [x] Part 5: network pointed at Pi-hole, IPv6 leak checked
- [x] Part 6: one extra list added
- [ ] Part 7: Unbound (optional)
- [x] Part 8: Tailscale ad-blocking away from home (2026-12-04: phone on mobile data shows in Query Log)
- [x] Part 9: Teleporter backup exported (2026-12-04 → `OneDrive\Backups\Pi-hole\`)
- [ ] Recommended: ~~v6~~ ✅, ~~Quad9~~ ✅, ~~HaGeZi Normal~~ ✅, ~~Ethernet~~ ✅ (Wi-Fi off); TIF list still to confirm
- [ ] Extras: conditional forwarding, `pi.home`, IPv6 leak, browser Secure DNS off
- [x] Public README updated with v6, Quad9, HaGeZi Normal (2026-12-04, https://github.com/Connxcting/pi-hole-homelab)
