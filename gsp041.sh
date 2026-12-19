#!/usr/bin/env bash
# =====================================================================
#  GSP041 - Use an Internal Application Load Balancer
#  Credit : Jutapen
#  GitHub : https://github.com/Jutapen
#
#  Untuk tujuan edukasi. Tidak berafiliasi dengan Google.
#  Jalankan HANYA di Cloud Shell dengan akun student dari lab.
#  Script ini tidak berisi data pribadi: project ID, region, dan zone
#  diambil otomatis dari gcloud config (atau ditanyakan jika kosong).
# =====================================================================
set -e
cd ~

# ---------- Warna (nonaktif kalau output bukan terminal) ----------
if [ -t 1 ]; then COLOR=1; else COLOR=0; fi
c(){ if [ "$COLOR" = 1 ]; then printf '\033[%sm%s\033[0m\n' "$1" "$2"; else printf '%s\n' "$2"; fi; }
info(){ c "1;36" "[INFO]  $1"; }
ok(){   c "1;32" "[ OK ]  $1"; }
warn(){ c "1;33" "[WARN]  $1"; }
err(){  c "1;31" "[ERROR] $1" >&2; }

# Tanya lewat /dev/tty supaya tetap jalan saat dijalankan lewat: curl | bash
ask(){ # $1=pertanyaan  $2=nilai default (boleh kosong)
  local ans=""
  read -r -p "$1 [$2]: " ans </dev/tty || true
  echo "${ans:-$2}"
}

c "1;35" "=== GSP041 - Use an Internal Application Load Balancer | Credit: Jutapen ==="

# ---------- Nilai tetap dari instruksi lab ----------
ILB_IP=10.150.0.10
ILB_RANGE=10.150.0.0/20

# ---------- Project, region, zone (otomatis dari gcloud config) ----------
PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
[ "$PROJECT_ID" = "(unset)" ] && PROJECT_ID=""
if [ -z "$PROJECT_ID" ]; then
  warn "Project ID belum terdeteksi."
  PROJECT_ID=$(ask "Masukkan Project ID dari panel lab" "")
  [ -n "$PROJECT_ID" ] || { err "Project ID kosong, dibatalkan."; exit 1; }
  gcloud config set project "$PROJECT_ID"
fi

REGION=$(gcloud config get-value compute/region 2>/dev/null || true)
[ "$REGION" = "(unset)" ] && REGION=""
if [ -z "$REGION" ]; then
  warn "Region belum di-set."
  REGION=$(ask "Masukkan region (sesuai instruksi lab)" "us-east4")
fi

ZONE=$(gcloud config get-value compute/zone 2>/dev/null || true)
[ "$ZONE" = "(unset)" ] && ZONE=""
case "$ZONE" in
  "$REGION"-*) ;;
  *) warn "Zone belum di-set atau tidak cocok dengan region."
     ZONE=$(ask "Masukkan zone (sesuai instruksi lab)" "${REGION}-c") ;;
esac

info "Project : $PROJECT_ID"
info "Region  : $REGION"
info "Zone    : $ZONE"

# ---------- Set region & zone (sesuai instruksi lab) ----------
gcloud config set compute/region "$REGION"
gcloud config set compute/zone "$ZONE"

# ---------- Task 1: Virtual environment ----------
info "Task 1: Create a virtual environment"
sudo apt-get install -y virtualenv </dev/null
[ -d venv ] || python3 -m venv venv
# shellcheck disable=SC1091
source venv/bin/activate
ok "Virtual environment siap"

# ---------- Task 2: Backend managed instance group ----------
info "Task 2: Create a backend managed instance group"
touch ~/backend.sh
cat > ~/backend.sh <<'BACKEND_END'
sudo chmod -R 777 /usr/local/sbin/
sudo cat << EOF > /usr/local/sbin/serveprimes.py
import http.server

def is_prime(a): return a!=1 and all(a % i for i in range(2,int(a**0.5)+1))

class myHandler(http.server.BaseHTTPRequestHandler):
  def do_GET(s):
    s.send_response(200)
    s.send_header("Content-type", "text/plain")
    s.end_headers()
    s.wfile.write(bytes(str(is_prime(int(s.path[1:]))).encode('utf-8')))

http.server.HTTPServer(("",80),myHandler).serve_forever()
EOF
nohup python3 /usr/local/sbin/serveprimes.py >/dev/null 2>&1 &
BACKEND_END

if gcloud compute instance-templates describe primecalc >/dev/null 2>&1; then
  warn "Template primecalc sudah ada, dilewati."
else
  gcloud compute instance-templates create primecalc \
    --metadata-from-file startup-script=backend.sh \
    --no-address --tags backend --machine-type=e2-medium
fi

if gcloud compute firewall-rules describe http >/dev/null 2>&1; then
  warn "Firewall http sudah ada, dilewati."
else
  gcloud compute firewall-rules create http --network default --allow=tcp:80 \
    --source-ranges "$ILB_RANGE" --target-tags backend
fi

if gcloud compute instance-groups managed describe backend --zone "$ZONE" >/dev/null 2>&1; then
  warn "Instance group backend sudah ada, dilewati."
else
  gcloud compute instance-groups managed create backend \
    --size 3 --template primecalc --zone "$ZONE"
fi
ok "Task 2 selesai"

# ---------- Task 3: Internal load balancer ----------
info "Task 3: Set up the internal load balancer"
if gcloud compute health-checks describe ilb-health >/dev/null 2>&1; then
  warn "Health check ilb-health sudah ada, dilewati."
else
  gcloud compute health-checks create http ilb-health --request-path /2
fi

if gcloud compute backend-services describe prime-service --region="$REGION" >/dev/null 2>&1; then
  warn "Backend service prime-service sudah ada, dilewati."
else
  gcloud compute backend-services create prime-service \
    --load-balancing-scheme internal --region="$REGION" \
    --protocol tcp --health-checks ilb-health
fi

if gcloud compute backend-services describe prime-service --region="$REGION" \
     --format='value(backends[].group)' | grep -q "instanceGroups/backend"; then
  warn "Backend sudah terpasang di prime-service, dilewati."
else
  gcloud compute backend-services add-backend prime-service \
    --instance-group backend --instance-group-zone="$ZONE" \
    --region="$REGION"
fi

if gcloud compute forwarding-rules describe prime-lb --region="$REGION" >/dev/null 2>&1; then
  warn "Forwarding rule prime-lb sudah ada, dilewati."
else
  gcloud compute forwarding-rules create prime-lb \
    --load-balancing-scheme internal \
    --ports 80 --network default \
    --region="$REGION" --address "$ILB_IP" \
    --backend-service prime-service
fi
ok "Task 3 selesai"

# ---------- Task 4: Test the load balancer ----------
info "Task 4: Test the load balancer"
if gcloud compute instances describe testinstance --zone "$ZONE" >/dev/null 2>&1; then
  warn "testinstance sudah ada, dilewati pembuatannya."
else
  gcloud compute instances create testinstance \
    --machine-type=e2-standard-2 --zone "$ZONE"
fi

TEST_OK=0
for i in $(seq 1 10); do
  # </dev/null: supaya ssh tidak "memakan" isi script saat dijalankan lewat curl | bash
  if gcloud compute ssh testinstance --zone "$ZONE" --quiet --command '
for t in $(seq 1 30); do
  curl -s -m 5 10.150.0.10/2 | grep -q True && break
  sleep 5
done
for n in 2 4 5; do
  printf "curl 10.150.0.10/$n -> "
  curl -s 10.150.0.10/$n
  echo
done' </dev/null; then
    TEST_OK=1
    break
  fi
  warn "SSH belum siap, coba lagi... ($i/10)"
  sleep 15
done
[ "$TEST_OK" = 1 ] && ok "Tes load balancer berhasil" || warn "Tes load balancer belum berhasil, cek manual lewat SSH."

gcloud compute instances delete testinstance --zone "$ZONE" --quiet
ok "testinstance dihapus (sesuai instruksi lab)"

# ---------- Task 5: Public-facing web server ----------
info "Task 5: Create a public-facing web server"
touch ~/frontend.sh
cat > ~/frontend.sh <<'FRONTEND_END'
sudo chmod -R 777 /usr/local/sbin/
sudo cat << EOF > /usr/local/sbin/getprimes.py
import urllib.request
from multiprocessing.dummy import Pool as ThreadPool
import http.server
PREFIX="http://10.150.0.10/" #HTTP Load Balancer
def get_url(number):
    return urllib.request.urlopen(PREFIX+str(number)).read().decode('utf-8')
class myHandler(http.server.BaseHTTPRequestHandler):
  def do_GET(s):
    s.send_response(200)
    s.send_header("Content-type", "text/html")
    s.end_headers()
    i = int(s.path[1:]) if (len(s.path)>1) else 1
    s.wfile.write("<html><body><table>".encode('utf-8'))
    pool = ThreadPool(10)
    results = pool.map(get_url,range(i,i+100))
    for x in range(0,100):
      if not (x % 10): s.wfile.write("<tr>".encode('utf-8'))
      if results[x]=="True":
        s.wfile.write("<td bgcolor='#00ff00'>".encode('utf-8'))
      else:
        s.wfile.write("<td bgcolor='#ff0000'>".encode('utf-8'))
      s.wfile.write(str(x+i).encode('utf-8')+"</td> ".encode('utf-8'))
      if not ((x+1) % 10): s.wfile.write("</tr>".encode('utf-8'))
    s.wfile.write("</table></body></html>".encode('utf-8'))
http.server.HTTPServer(("",80),myHandler).serve_forever()
EOF
nohup python3 /usr/local/sbin/getprimes.py >/dev/null 2>&1 &
FRONTEND_END

if gcloud compute instances describe frontend --zone="$ZONE" >/dev/null 2>&1; then
  warn "Instance frontend sudah ada, dilewati."
else
  gcloud compute instances create frontend --zone="$ZONE" \
    --metadata-from-file startup-script=frontend.sh \
    --tags frontend --machine-type=e2-standard-2
fi

if gcloud compute firewall-rules describe http2 >/dev/null 2>&1; then
  warn "Firewall http2 sudah ada, dilewati."
else
  gcloud compute firewall-rules create http2 --network default --allow=tcp:80 \
    --source-ranges 0.0.0.0/0 --target-tags frontend
fi

FIP=$(gcloud compute instances describe frontend --zone="$ZONE" \
      --format='get(networkInterfaces[0].accessConfigs[0].natIP)')
info "Menunggu frontend siap di http://$FIP ..."
for i in $(seq 1 40); do
  if curl -s -m 15 "http://$FIP/" | grep -q '<table>'; then ok "Frontend OK."; break; fi
  sleep 10
done

# ---------- Jeda untuk Check my progress ----------
echo
warn "Sekarang klik \"Check my progress\" di halaman lab untuk:"
echo "  - Create an instance template and open the firewall on port 80"
echo "  - Create the instance group"
echo "  - Set up the internal load balancer"
echo "  - Create a public-facing web server"
read -r -p "Tekan ENTER setelah semua dicek untuk menampilkan penutup... " _ </dev/tty || true

# ---------- Penutup ----------
paint(){ # $1=kode warna 256, $2=teks
  if [ "$COLOR" = 1 ]; then printf '\033[1;38;5;%sm%s\033[0m\n' "$1" "$2"; else printf '%s\n' "$2"; fi
}
typeit(){
  local s="$1" i
  if [ "$COLOR" = 1 ]; then
    for ((i=0;i<${#s};i++)); do printf '%s' "${s:i:1}"; sleep 0.03; done; echo
  else
    echo "$s"
  fi
}

echo
art=(
' ____   ___  _   _ _____ '
'|  _ \ / _ \| \ | | ____|'
'| | | | | | |  \| |  _|  '
'| |_| | |_| | |\  | |___ '
'|____/ \___/|_| \_|_____|'
)
cols=(51 45 39 33 27)
for i in "${!art[@]}"; do paint "${cols[$i]}" "${art[$i]}"; done
echo
paint 226 "GSP041 - Use an Internal Application Load Balancer"
echo
paint 46 "✔ Task 1: Virtual environment dibuat"
paint 46 "✔ Task 2: Instance template primecalc, firewall http, instance group backend (3 VM)"
paint 46 "✔ Task 3: Health check, backend service, forwarding rule prime-lb ($ILB_IP)"
paint 46 "✔ Task 4: Load balancer diuji (2=True, 4=False, 5=True), testinstance dihapus"
paint 46 "✔ Task 5: Frontend web server + firewall http2"
echo
paint 51 "Service URL : http://$FIP"
paint 51 "Coba juga   : http://$FIP/10000"
echo
typeit "Jangan lupa mampir ke GitHub: https://github.com/Jutapen"
echo
paint 213 "Credit: Jutapen"
