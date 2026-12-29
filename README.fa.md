# ocserv + RADIUS در Docker

[English](README.md)

ایمیج Docker و فایل Compose برای [ocserv](https://ocserv.openconnect-vpn.net/) (سرور OpenConnect VPN، سازگار با Cisco AnyConnect / Secure Client) که از یک سرور RADIUS خارجی برای این کارها استفاده می‌کند:

- **احراز هویت (Authentication):** نام کاربری و رمز عبور را RADIUS بررسی می‌کند.
- **مجوزدهی (Authorization):** تنظیمات هر کاربر (آدرس IP، routeها، DNS، محدودیت سرعت، مدت مجاز اتصال و گروه) از جواب RADIUS گرفته می‌شود.
- **حسابداری (Accounting):** شروع اتصال، گزارش‌های دوره‌ای و پایان اتصال، همراه با میزان ترافیک، به RADIUS فرستاده می‌شود.

همه‌ی تنظیمات اتصال به RADIUS از متغیرهای محیطی (environment variables) خوانده می‌شوند.

## فهرست

- [فایل‌ها](#files)
- [پیش‌نیازها](#requirements)
- [نصب با یک دستور](#one-line-install)
- [شروع سریع](#quick-start)
- [متغیرهای محیطی](#env)
- [گواهی TLS](#tls)
- [تنظیمات شبکه‌ی VPN](#network)
- [راه‌اندازی سرور RADIUS](#radius-server)
- [مجوزدهی هر کاربر با attributeهای RADIUS](#attributes)
- [گروه‌ها](#groups)
- [حسابداری (Accounting)](#accounting)
- [اتصال کلاینت‌ها](#clients)
- [کارهای روزمره](#operations)
- [عیب‌یابی](#troubleshooting)
- [نکات امنیتی](#security)

<a id="files"></a>
## فایل‌ها

| فایل | کاربرد |
|------|--------|
| `Dockerfile` | ایمیج Fedora 45 با ocserv 1.5 و radcli |
| `entrypoint.sh` | تنظیمات کلاینت RADIUS را از متغیرهای محیطی می‌سازد، اگر گواهی نگذاشته باشید گواهی self-signed می‌سازد، NAT را فعال و ocserv را اجرا می‌کند |
| `ocserv.conf` | تنظیمات ocserv (احراز هویت و accounting با RADIUS، شبکه‌ی VPN، DNS، TLS) |
| `docker-compose.yml` | تعریف سرویس: پورت‌ها، دسترسی‌ها، متغیرهای محیطی، volume گواهی |
| `.env.example` | نمونه برای ساختن فایل `.env` |
| `install.sh` | نصب با یک دستور: Docker را بررسی می‌کند، تنظیمات را می‌پرسد، `.env` را می‌سازد و سرویس را اجرا می‌کند |

### چرا Fedora و نه Debian؟

بیشتر سرورهای RADIUS الان درخواست‌هایی را که attribute `Message-Authenticator` ندارند رد می‌کنند. این وصله‌ی آسیب‌پذیری BlastRADIUS است ([CVE-2024-3596](https://blastradius.fail/)). ocserv دبیان با radcli 1.2.11 ساخته شده که این attribute را نمی‌فرستد، برای همین همه‌ی لاگین‌ها timeout می‌شوند. ocserv فدورا از radcli 1.5 به بالا استفاده می‌کند که آن را می‌فرستد.

<a id="requirements"></a>
## پیش‌نیازها

- Docker همراه با پلاگین Compose
- هاست لینوکسی با ماژول کرنل `tun` (`/dev/net/tun`)
- یک سرور RADIUS در دسترس (FreeRADIUS، Microsoft NPS، IBSng یا هر سرور سازگار با RFC 2865)
- پورت 443 TCP و UDP باز در فایروال هاست

<a id="one-line-install"></a>
## نصب با یک دستور

روی یک سرور لینوکسی که Docker دارد:

```sh
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/mohammadmostafavi/ocserv-radius/main/install.sh)" @ install
```

اسکریپت نصب این کارها را انجام می‌دهد:

1. بررسی می‌کند Docker و پلاگین Compose نصب و در حال اجرا باشند. اگر Docker نصب نباشد، روش نصبش را نشان می‌دهد و متوقف می‌شود.
2. این ریپوزیتوری را در `/opt/ocserv-radius` دانلود می‌کند.
3. آدرس سرور RADIUS، shared secret، پورت‌ها، NAS-Identifier، دامنه‌ی VPN و پورت VPN را می‌پرسد.
4. فایل `/opt/ocserv-radius/.env` را می‌سازد که فقط root می‌تواند آن را بخواند.
5. ایمیج را می‌سازد، سرویس را اجرا می‌کند و آدرس سرور و pin گواهی را نشان می‌دهد.

نمونه‌ی اجرا:

```
RADIUS server address: 10.0.0.10
RADIUS shared secret:
RADIUS authentication port [1812]:
RADIUS accounting port [1813]:
NAS-Identifier [ocserv]:
VPN domain or public IP [vpn.example.com]: vpn.example.com
VPN port (TCP and UDP) [443]:
Saved /opt/ocserv-radius/.env
...
ocserv is running.

  Server address : vpn.example.com
  Certificate pin: pin-sha256:FppWNRV1czIYRRWT6VZA+HyraMdHKUXxGu//cwDDj50=
  Install dir    : /opt/ocserv-radius
```

مقدارها نمی‌توانند فاصله، کوتیشن یا بک‌اسلش داشته باشند، چون radcli و `.env` آن‌ها را درست نمی‌خوانند.

**به‌روزرسانی:** همان دستور را دوباره اجرا کنید. جواب‌های فعلی شما پیش‌فرض هستند، پس برای نگه داشتن هر کدام فقط Enter بزنید. تغییرات دستی در فایل‌های پروژه مثل `ocserv.conf` با دانلود جدید پاک می‌شوند، ولی `.env` و `certs/` حفظ می‌شوند.

**حذف** (کانتینر، ایمیج و پوشه‌ی `/opt/ocserv-radius` همراه با `.env` و گواهی‌ها را پاک می‌کند):

```sh
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/mohammadmostafavi/ocserv-radius/main/install.sh)" @ uninstall
```

برای نصب در مسیر دیگر، `INSTALL_DIR` را بدهید، مثلاً `sudo INSTALL_DIR=/srv/ocserv bash -c "$(curl ...)" @ install`. برای حذف هم همان `INSTALL_DIR` را بدهید.

<a id="quick-start"></a>
## شروع سریع

راه‌اندازی دستی، بدون اسکریپت نصب:

```sh
git clone <this-repo> ocserv && cd ocserv
cp .env.example .env
```

فایل `.env` را ویرایش کنید و دست‌کم آدرس سرور RADIUS و shared secret را بنویسید:

```sh
RADIUS_SERVER=10.0.0.10
RADIUS_SECRET=MyStrongSharedSecret
VPN_DOMAIN=vpn.example.com
```

ساخت و اجرا:

```sh
docker compose up -d --build
docker compose logs -f ocserv
```

اگر همه چیز درست باشد، لاگ چیزی شبیه این است:

```
note: vhost:default: setting 'radius' as primary authentication method
note: setting 'radius' as accounting method
note: setting 'radius' as supplemental config option
listening (TCP) on 0.0.0.0:443...
listening (UDP) on 0.0.0.0:443...
```

بعد یک کلاینت وصل کنید (بخش [اتصال کلاینت‌ها](#clients)).

<a id="env"></a>
## متغیرهای محیطی

| متغیر | اجباری | پیش‌فرض | توضیح |
|-------|--------|---------|-------|
| `RADIUS_SERVER` | بله | | نام یا آدرس IP سرور RADIUS |
| `RADIUS_SECRET` | بله | | shared secretی که برای این کلاینت روی سرور RADIUS تعریف شده |
| `RADIUS_AUTH_PORT` | خیر | `1812` | پورت احراز هویت |
| `RADIUS_ACCT_PORT` | خیر | `1813` | پورت accounting |
| `RADIUS_NAS_IDENTIFIER` | خیر | `ocserv` | مقداری که به‌عنوان `NAS-Identifier` فرستاده می‌شود |
| `RADIUS_TIMEOUT` | خیر | `10` | چند ثانیه منتظر جواب بماند |
| `RADIUS_RETRIES` | خیر | `3` | تعداد تلاش دوباره قبل از شکست |
| `RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR` | خیر | `yes` | فقط برای سرورهای RADIUS قدیمی که در جوابشان `Message-Authenticator` نمی‌فرستند روی `no` بگذارید |
| `VPN_DOMAIN` | خیر | `vpn.example.com` | نام (CN) گواهی self-signedی که خودکار ساخته می‌شود |
| `VPN_PORT` | خیر | `443` | پورت VPN روی هاست، TCP و UDP |

اگر `RADIUS_SERVER` یا `RADIUS_SECRET` خالی باشد، `docker compose` اجرا نمی‌شود و خطایی مثل این می‌دهد:

```
required variable RADIUS_SERVER is missing a value: set RADIUS_SERVER in .env
```

تنظیمات کلاینت RADIUS در هر بار شروع کانتینر از روی این متغیرها دوباره ساخته می‌شود. برای تغییر یک مقدار، `.env` را ویرایش کنید و `docker compose up -d` بزنید.

<a id="tls"></a>
## گواهی TLS

اگر فایل `./certs/server-cert.pem` وجود نداشته باشد، در اولین اجرا یک گواهی self-signed ساخته و در `./certs/` ذخیره می‌شود. با این گواهی، کلاینت‌ها هشدار گواهی نشان می‌دهند.

برای محیط واقعی از گواهی معتبر استفاده کنید، مثلاً Let's Encrypt:

```sh
mkdir -p certs
cp /etc/letsencrypt/live/vpn.example.com/fullchain.pem certs/server-cert.pem
cp /etc/letsencrypt/live/vpn.example.com/privkey.pem   certs/server-key.pem
docker compose restart ocserv
```

بعد از هر تمدید گواهی، فایل‌ها را دوباره کپی و کانتینر را restart کنید.

<a id="network"></a>
## تنظیمات شبکه‌ی VPN

این تنظیمات در `ocserv.conf` هستند که داخل ایمیج قرار می‌گیرد. بعد از ویرایش، با `docker compose up -d --build` دوباره بسازید.

```ini
ipv4-network = 192.168.99.0/24   # رنج IP کلاینت‌ها
dns = 1.1.1.1                    # DNSی که به کلاینت داده می‌شود
dns = 8.8.8.8
route = default                  # همه‌ی ترافیک از VPN عبور کند
max-same-clients = 0             # بدون محدودیت در ocserv؛ سقف را RADIUS اعمال می‌کند
```

ocserv تعداد اتصال هم‌زمان را محدود نمی‌کند (`max-same-clients = 0`). این سقف را در سرور RADIUS اعمال کنید، مثلاً با `Simultaneous-Use` در FreeRADIUS. FreeRADIUS جلسه‌های باز را از روی رکوردهای accounting که ocserv می‌فرستد می‌شمارد. اتصال دوباره با همان cookie جلسه، مثل عوض شدن شبکه یا قطعی کوتاه، دوباره احراز هویت نمی‌شود و اتصال جدید حساب نمی‌شود.

نمونه‌ی split tunnel، که فقط ترافیک شبکه‌های شرکت از VPN عبور می‌کند:

```ini
route = 10.0.0.0/8
route = 172.16.0.0/12
```

هر کدام از این‌ها را RADIUS می‌تواند برای هر کاربر عوض کند (بخش‌های بعد).

برای استفاده از پورت دیگری روی هاست، مثلاً وقتی 443 اشغال است، در `.env` مقدار `VPN_PORT` را بگذارید و `docker compose up -d` بزنید:

```sh
VPN_PORT=8443
```

<a id="radius-server"></a>
## راه‌اندازی سرور RADIUS

سرور RADIUS باید این سرور VPN را به‌عنوان client (NAS) بشناسد، با همان shared secretی که در `RADIUS_SECRET` گذاشته‌اید. درخواست‌ها از آدرس IP هاست Docker فرستاده می‌شوند.

### نمونه با FreeRADIUS

`/etc/freeradius/3.0/clients.conf`:

```
client ocserv {
    ipaddr = 203.0.113.5          # IP عمومی یا داخلی هاست Docker
    secret = MyStrongSharedSecret
    shortname = ocserv
}
```

`/etc/freeradius/3.0/mods-config/files/authorize` (یک کاربر ساده که همه‌ی تنظیماتش از `ocserv.conf` می‌آید):

```
alice Cleartext-Password := "alice-password"
```

FreeRADIUS را restart کنید و با `radtest` تست کنید:

```sh
radtest alice alice-password 10.0.0.10 0 MyStrongSharedSecret
```

<a id="attributes"></a>
## مجوزدهی هر کاربر با attributeهای RADIUS

در `ocserv.conf` گزینه‌ی `groupconfig=true` فعال است، پس این attributeها اگر در جواب `Access-Accept` باشند روی اتصال همان کاربر اعمال می‌شوند:

| Attribute | اثر | مثال |
|-----------|-----|------|
| `Framed-IP-Address` | IP ثابت IPv4 برای کاربر | `192.168.99.50` |
| `Framed-IP-Netmask` | netmask همان آدرس | `255.255.255.0` |
| `Framed-Route` | routeی که به کلاینت داده می‌شود (به شکل CIDR). برای این کاربر جای routeهای `ocserv.conf` را می‌گیرد | `"10.20.0.0/16"` |
| `MS-Primary-DNS-Server` | DNS اول | `9.9.9.9` |
| `MS-Secondary-DNS-Server` | DNS دوم | `149.112.112.112` |
| `Session-Timeout` | حداکثر مدت اتصال، به ثانیه | `28800` |
| `Acct-Interim-Interval` | فاصله‌ی گزارش‌های accounting، به ثانیه | `300` |
| `RP-Upstream-Speed-Limit` | محدودیت آپلود کلاینت، به کیلوبایت بر ثانیه | `1024` |
| `RP-Downstream-Speed-Limit` | محدودیت دانلود کلاینت، به کیلوبایت بر ثانیه | `4096` |
| `Class` | نام گروه (بخش [گروه‌ها](#groups)) | `"vip"` |
| `Framed-IPv6-Address`، `Framed-IPv6-Prefix`، `DNS-Server-IPv6-Address` | معادل‌های IPv6 | |

نمونه در FreeRADIUS با IP ثابت، split tunnel، DNS اختصاصی، محدودیت ۸ ساعت اتصال و محدودیت سرعت:

```
bob Cleartext-Password := "bob-password"
    Framed-IP-Address = 192.168.99.50,
    Framed-Route = "10.20.0.0/16",
    MS-Primary-DNS-Server = 9.9.9.9,
    Session-Timeout = 28800,
    Acct-Interim-Interval = 300,
    RP-Upstream-Speed-Limit = 1024,
    RP-Downstream-Speed-Limit = 4096
```

بعد از اتصال `bob`، دستور `occtl` تنظیمات اعمال‌شده را نشان می‌دهد:

```
$ docker compose exec ocserv occtl show user bob
	Username: bob   Groupname: (none)
	IPv4: 192.168.99.50   P-t-P IPv4: 192.168.99.1
	DNS: 9.9.9.9
	Routes: 10.20.0.0/255.255.0.0
```

خروجی `occtl -j show user bob` هم شامل `"Limit RX": "1.0 MB/s"` و `"Limit TX": "4.1 MB/s"` است. RX یعنی چیزی که سرور از کلاینت دریافت می‌کند، پس همان آپلود کلاینت است.

ایمیج، attributeهای `MS-*-DNS-Server` و `RP-*-Speed-Limit` را به dictionary کتابخانه‌ی radcli اضافه می‌کند. dictionary پیش‌فرض این‌ها را ندارد و بدون آن‌ها ocserv این attributeها را بی‌صدا نادیده می‌گیرد.

<a id="groups"></a>
## گروه‌ها

RADIUS می‌تواند با attribute `Class` کاربر را در یک گروه بگذارد، یا با یک نام ساده (`"vip"`) یا به شکل `"OU=vip;staff"`. ocserv فقط گروه‌هایی را قبول می‌کند که می‌شناسد، پس آن‌ها را در `ocserv.conf` تعریف کنید:

```ini
select-group = vip
select-group = staff
```

کاربر در RADIUS:

```
carol Cleartext-Password := "carol-password"
    Class = "vip"
```

بعد از اتصال، `occtl show user carol` مقدار `Groupname: vip` را نشان می‌دهد. گروه در خروجی `occtl` و در accounting دیده می‌شود و کاربران AnyConnect می‌توانند آن را از لیست گروه‌ها انتخاب کنند.

ocserv اجازه نمی‌دهد فایل‌های `config-per-group` یا `config-per-user` همراه با `groupconfig` رادیوس استفاده شوند. در این حالت با خطای `specified config-per-user or config-per-group but supplemental config is 'radius'` اجرا نمی‌شود. تنظیمات مخصوص هر گروه (route، DNS، محدودیت‌ها) را به‌صورت attribute از RADIUS بفرستید. در FreeRADIUS این کار با یک ورودی `DEFAULT` که گروه را تشخیص می‌دهد، یا با policyهای unlang، انجام می‌شود.

<a id="accounting"></a>
## حسابداری (Accounting)

ocserv بسته‌های `Accounting-Request` را به `RADIUS_SERVER:RADIUS_ACCT_PORT` می‌فرستد:

- **Start** وقتی کاربر وصل می‌شود
- **Interim-Update** هر `stats-report-time` ثانیه (در `ocserv.conf` برابر 360). مقدار `Acct-Interim-Interval` از RADIUS این را برای هر کاربر عوض می‌کند.
- **Stop** وقتی کاربر قطع می‌شود، همراه با `Acct-Input-Octets`، `Acct-Output-Octets` و `Acct-Session-Time`

ocserv مقدار `NAS-Port` را نمی‌فرستد. policy پیش‌فرض `acct_unique` در FreeRADIUS از آن استفاده می‌کند، پس اگر رکوردهای accounting با هم قاطی شدند، `NAS-Port` را از بخش `acct_unique` حذف کنید.

<a id="clients"></a>
## اتصال کلاینت‌ها

### OpenConnect (لینوکس، macOS، ویندوز)

```sh
sudo openconnect vpn.example.com
```

اگر پورت دیگری گذاشته‌اید: `sudo openconnect vpn.example.com:8443`

با گواهی self-signed، openconnect به سرور اعتماد نمی‌کند و fingerprint آن را به شکل `pin-sha256:...` چاپ می‌کند. fingerprint را روی سرور بررسی کنید و بعد صریحاً به آن اعتماد کنید:

```sh
# روی سرور
openssl x509 -in certs/server-cert.pem -pubkey -noout \
  | openssl pkey -pubin -outform der \
  | openssl dgst -sha256 -binary | base64

# روی کلاینت
sudo openconnect --servercert pin-sha256:<base64-from-above> vpn.example.com
```

لاگین بدون تعامل، برای اسکریپت‌ها:

```sh
echo 'alice-password' | sudo openconnect --user alice --passwd-on-stdin vpn.example.com
```

### Cisco AnyConnect / Secure Client و اپ‌های موبایل

آدرس سرور را `vpn.example.com` (یا `vpn.example.com:8443`) وارد کنید و با نام کاربری و رمز RADIUS وارد شوید. گزینه‌ی `cisco-client-compat = true` در `ocserv.conf` فعال است. روی اندروید و iOS هم می‌توانید از اپ‌های رسمی OpenConnect یا اپ‌های سازگار با AnyConnect استفاده کنید.

<a id="operations"></a>
## کارهای روزمره

```sh
# لاگ‌ها
docker compose logs -f ocserv

# کاربران متصل
docker compose exec ocserv occtl show users

# جزئیات یک کاربر (IP، DNS، routeها، ترافیک)
docker compose exec ocserv occtl show user alice

# قطع کردن یک کاربر
docker compose exec ocserv occtl disconnect user alice

# وضعیت سرور
docker compose exec ocserv occtl show status

# اعمال .env جدید (تنظیمات RADIUS)
docker compose up -d

# اعمال تغییرات ocserv.conf یا Dockerfile
docker compose up -d --build
```

<a id="troubleshooting"></a>
## عیب‌یابی

**همه‌ی لاگین‌ها گیر می‌کنند و بعد شکست می‌خورند. در لاگ `error receiving sec-mod reply: Connection timed out` دیده می‌شود.**
ocserv جواب قابل‌استفاده‌ای از RADIUS نمی‌گیرد. به این ترتیب بررسی کنید:
1. سرور RADIUS از هاست Docker روی UDP 1812/1813 در دسترس باشد. فایروال بین دو سرور معمولاً این پورت‌ها را می‌بندد.
2. سرور RADIUS آدرس IP این هاست را به‌عنوان client داشته باشد، با دقیقاً همان secretی که در `RADIUS_SECRET` است.
3. لاگ سرور RADIUS را ببینید. FreeRADIUS درخواست‌هایی را که به‌خاطر نداشتن `Message-Authenticator` رد می‌شوند با `Packet does not contain required Message-Authenticator attribute` لاگ می‌کند. این ایمیج آن attribute را می‌فرستد. اگر باز هم این پیام را می‌بینید، درخواست از این ایمیج نمی‌آید.

**لاگین فقط با یک سرور RADIUS قدیمی شکست می‌خورد و لاگ سرور مشکلی نشان نمی‌دهد.**
احتمالاً سرور در جوابش `Message-Authenticator` نمی‌گذارد و radcli جواب را دور می‌اندازد. اگر می‌شود سرور را به‌روز کنید. اگر نه، در `.env` مقدار `RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR=no` بگذارید و `docker compose up -d` بزنید. این کار محافظت در برابر BlastRADIUS را ضعیف می‌کند.

**برای کاربری که باید کار کند `Login failed.` می‌آید.**
RADIUS جواب `Access-Reject` داده. علت را در لاگ RADIUS ببینید: رمز اشتباه، کاربر ناشناخته یا یک قانون policy.

**وصل می‌شود ولی اینترنت ندارد.**
بررسی کنید کانتینر `NET_ADMIN`، `/dev/net/tun` و `net.ipv4.ip_forward=1` را داشته باشد (همه در `docker-compose.yml` هستند) و فایروال هاست اجازه‌ی forward بدهد. قانون NAT را این‌طور ببینید:
```sh
docker compose exec ocserv iptables -t nat -S POSTROUTING
```

**یک attribute رادیوس اثری ندارد.**
- مطمئن شوید attribute در `Access-Accept` سرور RADIUS هست. FreeRADIUS را در حالت debug (`freeradius -X`) اجرا کنید تا جواب را ببینید.
- گروه‌های `Class` باید با `select-group` در `ocserv.conf` تعریف شده باشند.
- `Framed-Route` باید به شکل CIDR باشد، مثل `"10.20.0.0/16"`.

**`specified config-per-user or config-per-group but supplemental config is 'radius'`**
بخش [گروه‌ها](#groups) را ببینید. فایل‌های per-group با `groupconfig` رادیوس قابل استفاده نیستند.

**هشدار گواهی در کلاینت.**
از گواهی self-signed استفاده می‌کنید. بخش [گواهی TLS](#tls) را ببینید.

<a id="security"></a>
## نکات امنیتی

- برای `RADIUS_SECRET` یک مقدار طولانی و تصادفی بگذارید. هیچ‌وقت `.env` را commit نکنید.
- RADIUS روی UDP رمزنگاری نمی‌شود (فقط فیلد رمز عبور مبهم می‌شود). ترافیک RADIUS را روی شبکه‌ی خصوصی یا یک VPN بین دو سرور نگه دارید.
- روی سرور RADIUS، پورت‌های UDP 1812/1813 را فقط برای IP این هاست باز کنید.
- در محیط واقعی از گواهی TLS معتبر استفاده کنید.
- `RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR=yes` را نگه دارید، مگر اینکه سرور RADIUS شما از آن پشتیبانی نکند.
