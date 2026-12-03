# Sunshine ERP — Local Thermal Label Print Agent

Windows PC par connected **TSC Thermal Printer (`TSC TE244`)** par browser ke Portrait/Landscape popup ke bina direct `100 × 65 mm` labels print karne ke liye lightweight agent.

## Kaise Chalayein (Zero Install Required)

1. **`Start-Print-Agent.bat`** par double-click karein (ya permanent background run ke liye ek baar **`Install-AutoStart.bat`** run karein taaki PC start hote hi agent automatically background me chalu rahe).
2. Browser me **Sunshine ERP** kholein -> Job Card -> **Print Labels** -> **Start Roll No. / End Roll No.** daalein -> **Direct Print (`TSC TE244`)** par click karein.
3. Agar Chrome pehli baar **"Allow this site to connect to local network / localhost"** puchhe, to **Allow** click kar dein.

## Requirements
- Windows 10 / 11 (built-in PowerShell + .NET, koi external software nahi chahiye)
- TSC printer driver Windows me installed hona chahiye (e.g. `TSC TE244`)
