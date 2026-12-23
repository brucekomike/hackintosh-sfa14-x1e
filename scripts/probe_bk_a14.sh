#!/usr/bin/env bash
set -euo pipefail

HOST="${1:-BK-A14}"
OUT_DIR="$(cd "$(dirname "$0")/.." && pwd)/data"
TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_FILE="${OUT_DIR}/${HOST}-${TIMESTAMP}.txt"

mkdir -p "$OUT_DIR"

echo "Probing ${HOST} (read-only) -> ${OUT_FILE}"

ssh -o BatchMode=yes -o ConnectTimeout=5 "$HOST" "powershell -NoProfile -Command \"
  '=== SYSTEM ===';
  Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer,Model,SystemType,TotalPhysicalMemory | Format-List;
  '=== CPU ===';
  Get-CimInstance Win32_Processor | Select-Object Name,Architecture,NumberOfCores,NumberOfLogicalProcessors,MaxClockSpeed | Format-List;
  '=== BIOS ===';
  Get-CimInstance Win32_BIOS | Select-Object Manufacturer,SMBIOSBIOSVersion,ReleaseDate | Format-List;
  '=== BASEBOARD ===';
  Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product,Version | Format-List;
  '=== OS ===';
  Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,OSArchitecture | Format-List;
  '=== SECURE BOOT ===';
  try { Confirm-SecureBootUEFI } catch { 'Unknown/Unavailable' };
  '=== GPU ===';
  Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,CurrentHorizontalResolution,CurrentVerticalResolution,CurrentRefreshRate | Format-List;
  '=== DISKS & VOLUMES ===';
  Get-CimInstance Win32_DiskDrive | Select-Object Model,InterfaceType,MediaType,Size | Format-List;
  Get-Volume | Select-Object DriveLetter,FileSystemLabel,FileSystem,SizeRemaining,Size | Format-Table -AutoSize;
  Get-Partition | Select-Object DiskNumber,PartitionNumber,DriveLetter,Type,Size | Format-Table -AutoSize;
  '=== NETWORK ===';
  Get-CimInstance Win32_NetworkAdapter | Where-Object { \$_.PhysicalAdapter -eq \$true } | Select-Object Name,AdapterType,MACAddress,NetConnectionID | Format-List;
  '=== AUDIO ===';
  Get-CimInstance Win32_SoundDevice | Select-Object Name,Manufacturer,Status | Format-List;
\"" > "$OUT_FILE"

echo "Saved snapshot to ${OUT_FILE}"
