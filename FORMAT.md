# ConvertTo-QRCodes.ps1 : fichier → série de QR codes

Le script demande toujours un mot de passe et chiffre toujours le fichier (voir « Chiffrement »).

Script 100 % PowerShell natif (Windows PowerShell 5.1 ou PowerShell 7+). Aucun module, aucune DLL, aucun appel réseau : l'encodeur QR (Reed-Solomon, masques, versions 1 à 40), l'écriture PNG et l'écriture GIF animé sont codés dans le script.

## Utilisation

```powershell
# Demande le mot de passe, puis produit PNG + GIF animé + diaporama HTML dans .\QR_Output\<nom>_<ID>\
.\ConvertTo-QRCodes.ps1 -Path .\secret.txt

# QR moins denses (plus faciles à lire), plus de correction d'erreur, HTML seulement
.\ConvertTo-QRCodes.ps1 -Path C:\temp\photo.jpg -ChunkSize 300 -ErrorCorrection Q -Format Html
```

Si l'exécution de scripts est bloquée : `powershell -ExecutionPolicy Bypass -File .\ConvertTo-QRCodes.ps1 -Path .\secret.txt`

| Paramètre | Défaut | Rôle |
|---|---|---|
| `-Path` | (obligatoire) | Fichier à convertir |
| `-OutputDirectory` | `QR_Output\<nom>_<ID>` à côté du script | Dossier de sortie |
| `-ChunkSize` | 500 | Octets de données par QR (plus petit = QR moins denses mais plus nombreux) |
| `-ErrorCorrection` | M | L, M, Q ou H (7 / 15 / 25 / 30 % de redondance) |
| `-Version` | 0 (auto) | Force la version QR 1 à 40 |
| `-ModuleSize` | 8 | Pixels par module dans les PNG et le HTML |
| `-GifModuleSize` | 4 | Pixels par module dans le GIF |
| `-Border` | 4 | Marge blanche en modules |
| `-Format` | Png, Gif, Html | Sorties à produire |
| `-FrameDelayMs` | 800 | Durée d'affichage de chaque QR (GIF et HTML) |
| `-Password` | (demandé au clavier) | Facultatif : mot de passe en `SecureString`, pour un usage automatisé |

## Chiffrement (toujours actif)

Le mot de passe est demandé deux fois, en saisie masquée. Le fichier est placé dans une archive ZIP chiffrée en **AES-256**, au format standard WinZip AE-2. On peut l'ouvrir avec 7-Zip, WinRAR, PeaZip, ou ZArchiver sur Android. L'Explorateur de Windows, lui, ne sait pas ouvrir ce type d'archive.

L'archive est construite **entièrement en mémoire** : le fichier n'est jamais écrit en clair sur le disque, et la copie en clair est effacée de la mémoire du script après chiffrement. Les QR, le GIF, le HTML, `packets.txt` et `manifest.json` ne contiennent que l'archive chiffrée.

Le format impose les choix suivants :
- **Clés.** Elles sont dérivées du mot de passe par PBKDF2-HMAC-SHA1 avec 1000 itérations et un sel aléatoire de 16 octets. Le nombre d'itérations est fixé par le format, donc **un mot de passe long** (une phrase de passe) est indispensable.
- **Chiffrement.** AES-256 en mode CTR.
- **Intégrité.** Un code HMAC-SHA1 détecte toute modification ou un mauvais mot de passe.
- **Ce qui reste visible.** Comme dans toute archive ZIP chiffrée, le **nom du fichier** et sa **taille d'origine** apparaissent en clair dans les en-têtes de l'archive. Le contenu, lui, est chiffré.

Le manifeste (paquet 0) décrit l'archive : `name` = `archive-<nom sans extension>.zip` (ex. `archive-secret.zip`, qui contient `secret.txt`), et `size`/`sha256` sont ceux de l'archive chiffrée. Il ajoute aussi `"container":"zip-aes256"`.

### Ce qui est produit

- `packet_0000.png`, `packet_0001.png`, … : un QR par paquet.
- `<nom>.gif` : GIF animé qui boucle sur tous les paquets.
- `<nom>.html` : diaporama autonome, conseillé pour le transfert. On peut y régler le délai, faire pause (Espace), avancer ou reculer (flèches), passer en plein écran (F), et ne rejouer que certains paquets (ex. `0,3,7-9`) pour compléter ceux qui manquent.
- `packets.txt` : le texte exact de chaque QR, un par ligne. Pratique pour développer l'application de reconstruction sans scanner.
- `manifest.json` : le manifeste en clair.

## Format des paquets (QRF1)

Chaque QR contient une ligne de texte :

```
QRF1:<ID>:<INDEX>:<TOTAL>:<CRC32>:<DONNEES>
```

| Champ | Contenu |
|---|---|
| `QRF1` | Signature et version du format |
| `ID` | 8 caractères hexadécimaux majuscules : les 4 premiers octets du SHA-256 de l'archive chiffrée. Ils identifient la série, ce qui permet d'ignorer les QR d'un autre fichier. |
| `INDEX` | Numéro du paquet, en décimal, de `0` à `TOTAL-1` |
| `TOTAL` | Nombre total de paquets de la série, manifeste compris |
| `CRC32` | CRC-32 (IEEE, celui de zip/PNG) des octets décodés de `DONNEES`, 8 hex majuscules |
| `DONNEES` | Octets du paquet encodés en **Base45** (RFC 9285) |

Pour séparer les champs, on coupe la ligne sur les **5 premiers** `:` seulement, car l'alphabet Base45 contient lui-même `:`.

Pourquoi Base45 : tous les caractères (`0-9 A-Z espace $ % * + - . / :`) appartiennent au mode alphanumérique des QR codes, le plus compact pour du texte (~97 % d'efficacité contre 75 % pour du Base64). Et le contenu reste du texte pur, que tous les lecteurs de QR (ZXing, ML Kit, Vision…) renvoient sans altération, contrairement aux octets binaires bruts.

### Paquet 0 : le manifeste

`DONNEES` décodé = JSON UTF-8, par exemple :

```json
{"format":"QRF1","name":"archive-secret.zip","size":172,"sha256":"2ebe…1559","encoding":"none","payload":172,"chunk":500,"packets":2,"container":"zip-aes256"}
```

| Clé | Signification |
|---|---|
| `name` | Nom de l'archive transmise (`archive-<nom sans extension>.zip`) |
| `size` | Taille de l'archive chiffrée, en octets |
| `sha256` | SHA-256 de l'archive chiffrée, en hex minuscules |
| `encoding` | `none` : l'archive ZIP est déjà compressée avant chiffrement. La valeur `gzip` est réservée aux anciennes séries non chiffrées. |
| `container` | `zip-aes256` : la charge est une archive ZIP chiffrée en AES-256 |
| `payload` | Taille de la charge transmise (après compression éventuelle) |
| `chunk` | Taille maximale des données d'un paquet |
| `packets` | Égal à `TOTAL` |

### Paquets 1 à TOTAL-1 : les données

Le paquet `i` contient les octets `[(i-1)*chunk, i*chunk)` de la charge. Le dernier peut être plus court.

## Page de reconstruction : `Reconstruction.html`

C'est une page HTML autonome, d'un seul fichier, sans librairie ni accès réseau.

1. Ouvrir la page, appuyer sur **Démarrer la caméra** et filmer le diaporama `<nom>.html`. L'ordre n'a pas d'importance, et un compteur indique la progression.
2. S'il manque des paquets, « copier » à côté de « Manquants » donne une liste du type `3,7-9`, à coller dans le champ « Paquets » du diaporama.
3. Quand tout est reçu, la page vérifie la taille et le SHA-256, puis propose le téléchargement.
4. Pour une archive chiffrée, deux possibilités :
   - **télécharger le `.zip` chiffré**, à ouvrir ensuite avec une application ZIP ;
   - **déchiffrer sur place** en saisissant le mot de passe. Un mauvais mot de passe est signalé et rien n'est produit.

Autres points :
- **Décodeur.** La page utilise le détecteur QR natif du navigateur. S'il n'existe pas (Chrome Windows, Firefox…), un décodeur intégré prend le relais sans rien changer à l'écran.
- **Reprise.** La progression est conservée si la page est rechargée. « Réinitialiser » l'efface.
- **Sans caméra.** « Importer des images » accepte des PNG, des captures d'écran ou `packets.txt`.

**Accès à la caméra.** Les navigateurs ne l'autorisent que sur une page « sécurisée » :
- Sur PC (webcam), ouvrir le fichier directement dans Chrome, Edge ou Firefox suffit.
- Sur téléphone, la page doit être servie en HTTPS. N'importe quel hébergement statique convient : la page ne contient aucune donnée.

## Reconstruction : algorithme (pour une autre application)

1. Scanner en continu. Pour chaque texte lu commençant par `QRF1:`, découper sur les 5 premiers `:`.
2. Décoder `DONNEES` en Base45 et vérifier le CRC-32 (rejeter le paquet sinon).
3. Ranger le paquet par `ID` puis `INDEX`, en ignorant les doublons. Afficher la progression `reçus / TOTAL`, et la liste des index manquants à rejouer dans le HTML.
4. Une fois les `TOTAL` paquets reçus : concaténer les paquets 1 à TOTAL-1 dans l'ordre, décompresser en GZip si `encoding = gzip`, puis vérifier la taille et le SHA-256 du manifeste.
5. Enregistrer le fichier sous `name`.

Décodage Base45 : on lit le texte par groupes de 3 caractères `c d e`, avec `n = c + d×45 + e×2025` (valeurs dans l'alphabet `0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:`), ce qui donne 2 octets `n >> 8` puis `n & 0xFF`. Un groupe final de 2 caractères `c d` donne 1 octet `c + d×45`.

## Ordres de grandeur

Avec les réglages par défaut (500 octets par paquet, niveau M), on obtient des QR version 18 (89×89 modules), soit environ 2 paquets par Ko de charge. Sous PowerShell 7, un fichier de 40 Ko donne 81 QR en 10 secondes environ, GIF compris. Windows PowerShell 5.1 est plus lent, compter quelques fois plus.
