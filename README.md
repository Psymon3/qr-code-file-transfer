# qr-code-file-transfer

Transfert de fichier par série de QR codes générés avec PowerShell natif.

Convertit n'importe quel fichier en une série de QR codes chiffrés (PNG, GIF animé, diaporama HTML), puis le reconstitue à partir des QR scannés.

- **`ConvertTo-QRCodes.ps1`** : script 100 % PowerShell natif (Windows PowerShell 5.1 ou PowerShell 7+), sans module ni appel réseau. Le fichier est toujours chiffré (ZIP AES-256, format WinZip AE-2) avant d'être découpé en QR codes.
- **`Reconstruction.html`** : page autonome qui lit les QR codes et reconstitue l'archive chiffrée.
- **`FORMAT.md`** : description complète du format des paquets, des paramètres et du chiffrement.

## Démarrage rapide

```powershell
.\ConvertTo-QRCodes.ps1 -Path .\secret.txt
```

Le mot de passe est demandé au clavier. Les sorties sont écrites dans `.\QR_Output\<nom>_<ID>\`. Voir [FORMAT.md](FORMAT.md) pour tous les paramètres.

## Licence

MIT, voir [LICENSE](LICENSE).
