/*
 * DbDumpService.ets —— 通道 B：整库快照备份/恢复（机器原样还原，适合同版本灾备）
 * 底层：Database.dumpDatabase / restoreDatabase（AIDB 二进制快照：建表 SQL + 全部行 + id/时间戳）
 *       + FilePickerHelper（DocumentViewPicker 免权限选路）
 * 与通道 A（JsonMigrationService）实现完全隔离：不调用 exportItemsJson/importItemsJson。
 */

import { dumpDatabase, restoreDatabase, queryAll } from './Database';
import { pickSaveFile, pickOpenFile, writeBinaryFile, readBinaryFile, describeFile } from './FilePickerHelper';

export interface SnapshotExportOutcome {
  path: string;
  bytes: number;
  count: number;
  sizeText: string;
}

export interface SnapshotRestoreOutcome {
  path: string;
  restored: number;
}

export async function exportSnapshotToPickedFile(context: Context, fileName: string): Promise<SnapshotExportOutcome> {
  const rows = await queryAll();
  const data: Uint8Array = await dumpDatabase();
  const path: string = await pickSaveFile(context, fileName, '.aidb');
  const written: number = writeBinaryFile(path, data);
  const outcome: SnapshotExportOutcome = {
    path: path,
    bytes: written,
    count: rows.length,
    sizeText: describeFile(path)
  };
  return outcome;
}

export async function restoreSnapshotFromPickedFile(context: Context): Promise<SnapshotRestoreOutcome> {
  const path: string = await pickOpenFile(context, '.aidb');
  const data: Uint8Array = readBinaryFile(path);
  if (data.length === 0) {
    throw new Error('快照文件为空');
  }
  await restoreDatabase(data);
  const rows = await queryAll();
  const outcome: SnapshotRestoreOutcome = { path: path, restored: rows.length };
  return outcome;
}
