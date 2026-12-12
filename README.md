# qr-code-file-transfer

Transférer un fichier d'un appareil à un autre **uniquement par l'image** : le fichier est chiffré, découpé en une série de QR codes affichés à l'écran, puis reconstitué en les filmant avec un téléphone ou une webcam. Aucun réseau, aucun câble, aucune clé USB.

- **`ConvertTo-QRCodes.ps1`** : script 100 % PowerShell natif (Windows PowerShell 5.1 ou PowerShell 7+), sans module, sans DLL, sans appel réseau. Le fichier est toujours chiffré en AES-256 avant d'être découpé.
- **`Reconstruction.html`** : page autonome qui lit les QR codes et reconstitue le fichier. Elle est en ligne ici : **https://psymon3.github.io/qr-code-file-transfer/Reconstruction.html**
- **`FORMAT.md`** : description technique complète (format des paquets, chiffrement, algorithme de reconstruction).

## Tutoriel

### 1. Sur l'ordinateur source : générer les QR codes

Téléchargez `ConvertTo-QRCodes.ps1` (bouton **Code → Download ZIP**, ou `git clone`), ouvrez PowerShell dans son dossier, puis lancez :

```powershell
.\ConvertTo-QRCodes.ps1 -Path C:\chemin\vers\mon-fichier.pdf
```

Si Windows bloque l'exécution du script :

```powershell
powershell -ExecutionPolicy Bypass -File .\ConvertTo-QRCodes.ps1 -Path C:\chemin\vers\mon-fichier.pdf
```

Le script demande un **mot de passe** deux fois (saisie masquée). Choisissez une phrase de passe longue : c'est elle qui protège le fichier.

Le résultat est écrit dans `QR_Output\<nom>_<ID>\` à côté du script :

| Fichier | Usage |
|---|---|
| `<nom>.html` | **Diaporama des QR codes, à utiliser pour le transfert** |
| `<nom>.gif` | Le même diaporama en GIF animé |
| `packet_0000.png`, … | Un PNG par QR code |
| `packets.txt`, `manifest.json` | Contenu texte des QR et manifeste, pour le débogage |

### 2. Afficher le diaporama

Ouvrez `<nom>.html` dans un navigateur sur l'ordinateur source, de préférence en plein écran (touche **F**).

| Touche / contrôle | Effet |
|---|---|
| Espace | Pause / lecture |
| ← → | QR précédent / suivant |
| F | Plein écran |
| Délai | Durée d'affichage de chaque QR |
| Paquets | Rejouer seulement certains QR, par exemple `3,7-9` |

### 3. Sur l'appareil de destination : reconstituer le fichier

1. Ouvrez **https://psymon3.github.io/qr-code-file-transfer/Reconstruction.html** sur le téléphone (ou ouvrez `Reconstruction.html` en local sur un PC équipé d'une webcam).
2. Appuyez sur **Démarrer la caméra** et filmez le diaporama. L'ordre n'a pas d'importance, un compteur montre la progression.
3. S'il manque des paquets, touchez **copier** à côté de « Manquants », puis collez la liste dans le champ **Paquets** du diaporama pour ne rejouer que ceux-là.
4. Une fois tous les paquets reçus, la page vérifie la taille et l'empreinte SHA-256, puis vous propose :
   - **Déchiffrer** sur place en saisissant le mot de passe, pour récupérer directement le fichier d'origine ;
   - ou **télécharger le `.zip` chiffré**, à ouvrir ensuite avec 7-Zip, WinRAR, PeaZip ou ZArchiver (Android). L'Explorateur Windows ne sait pas ouvrir ce type d'archive.

La progression est conservée si la page est rechargée ; **Réinitialiser** l'efface. Sans caméra, **Importer des images** accepte les PNG, des captures d'écran ou `packets.txt`.

La page ne contient aucune donnée et n'envoie rien sur le réseau : tout se passe dans le navigateur. L'adresse en HTTPS sert uniquement à autoriser l'accès à la caméra sur téléphone.

## Réglages utiles

```powershell
# QR moins denses (plus faciles à lire), plus de correction d'erreur, diaporama HTML seulement
.\ConvertTo-QRCodes.ps1 -Path .\photo.jpg -ChunkSize 300 -ErrorCorrection Q -Format Html
```

| Paramètre | Défaut | Rôle |
|---|---|---|
| `-ChunkSize` | 500 | Octets par QR : plus petit = QR plus faciles à lire mais plus nombreux |
| `-ErrorCorrection` | M | L, M, Q ou H (7 / 15 / 25 / 30 % de redondance) |
| `-FrameDelayMs` | 800 | Durée d'affichage de chaque QR |
| `-Format` | Png, Gif, Html | Sorties à produire |
| `-OutputDirectory` | `QR_Output\<nom>_<ID>` | Dossier de sortie |

La liste complète est dans [FORMAT.md](FORMAT.md). Ordre de grandeur : environ 2 QR par Ko avec les réglages par défaut.

**Conseils de lecture** : augmentez la luminosité de l'écran source, évitez les reflets, et si la caméra peine, réduisez `-ChunkSize` ou allongez le délai.

## Sécurité

- Chiffrement ZIP AES-256 (WinZip AE-2), clé dérivée du mot de passe par PBKDF2-HMAC-SHA1 (1000 itérations, imposé par le format) : **utilisez une phrase de passe longue**.
- Le fichier n'est jamais écrit en clair sur le disque par le script ; les QR ne contiennent que l'archive chiffrée.
- Comme dans toute archive ZIP chiffrée, **le nom du fichier et sa taille restent visibles**.

## Licence

MIT, voir [LICENSE](LICENSE).
