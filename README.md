# GSP041 (Use an Internal Application Load Balancer)

Script otomatis untuk lab Google Cloud Skills Boost **GSP041 - Use an Internal Application Load Balancer**.

Credit: **Jutapen** | GitHub: https://github.com/Jutapen

## Cara pakai (satu baris)

Buka **Cloud Shell** di akun student lab, lalu jalankan:

```bash
curl -fsSL https://raw.githubusercontent.com/Jutapen/GSP041-Use-an-Internal-Application-Load-Balancer/main/gsp041.sh | bash
```

Script mengambil project ID, region, dan zone otomatis dari `gcloud config`. Kalau ada yang kosong, script akan bertanya.

## Langkah manual (GUI)

1. Buka halaman lab, klik **Start Lab**.
2. Buka **Open Google Cloud console** di jendela Incognito, lalu login dengan username dan password dari panel *Lab setup and access*.
3. Klik **Activate Cloud Shell** di bagian atas console.
4. Jalankan perintah satu baris di atas.
5. Saat script berhenti dengan pesan kuning, kembali ke halaman lab dan klik semua tombol **Check my progress**:
   - Create an instance template and open the firewall on port 80
   - Create the instance group
   - Set up the internal load balancer
   - Create a public-facing web server
6. Kembali ke Cloud Shell, tekan **ENTER** untuk menampilkan penutup.
7. (Opsional) Cek hasil di console: **Compute Engine > VM instances** harus menampilkan 3 VM `backend` dan 1 VM `frontend`. Buka **External IP** `frontend` di browser untuk melihat matriks bilangan prima (hijau = prima). Coba tambahkan angka di path, misalnya `http://IP-FRONTEND/10000`.

## Yang normal terjadi

- Muncul `Connection refused` saat SSH pertama ke `testinstance`. VM baru dibuat dan SSH belum siap. Script mencoba ulang otomatis.
- Pesan `Permanently added ... to the list of known hosts` hanya peringatan biasa.
- Status health check backend bisa tampil `0 healthy` sementara waktu. Pada pengujian, tes `curl` ke load balancer tetap berhasil, jadi script tidak menunggu status ini.
- Hasil tes: `10.150.0.10/2 -> True`, `/4 -> False`, `/5 -> True`.
- `testinstance` sengaja dibuat lalu dihapus, sesuai Task 4.
- Ada jeda beberapa menit saat menunggu frontend siap karena startup script VM perlu waktu.
- Menjalankan ulang script aman: resource yang sudah ada dilewati dengan pesan `sudah ada, dilewati`.
- Menambahkan angka yang sangat besar di path frontend bisa membuat halaman timeout. Ini keterbatasan contoh kode dari lab.

## Disclaimer

- Proyek ini dibuat untuk **tujuan edukasi**.
- **Tidak berafiliasi** dengan Google atau Google Cloud.
- Gunakan hanya dengan **akun student sementara dari lab**, bukan akun Google Cloud pribadi, agar tidak ada biaya atau konflik.
- Pahami isi script sebelum menjalankannya. Kamu bertanggung jawab atas penggunaannya.

## Lisensi

MIT. Lihat file [LICENSE](LICENSE).

Jangan lupa mampir ke GitHub: https://github.com/Jutapen

Credit: Jutapen
