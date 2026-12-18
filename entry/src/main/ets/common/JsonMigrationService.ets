/*
 * JsonMigrationService.ets —— 通道 A：JSON 导出/导入（人类可读、可编辑、跨机器搬运）
 * 底层：Database.exportItemsJson / importItemsJson（JSON.stringify / JSON.parse 对象序列化）
 *       + FilePickerHelper（DocumentViewPicker 免权限选路）
 * 与通道 B（DbDumpService 的 AIDB 二进制快照）实现完全隔离，不复用任何函数。
 */

import { exportItemsJson, importItemsJson, queryAll, ImportResult } from './Database';
import { pickSaveFile, pickOpenFile, writeTextFile, readTextFile } from './FilePickerHelper';
import { readJsonInfo, JsonPayloadInfo } from './MigrationTypes';

export interface JsonExportOutcome {
  path: string;
  bytes: number;
  count: number;
}

export interface JsonImportOutcome {
  path: string;
  imported: number;
  skipped: number;
  strategy: string;
}

export async function exportJsonToPickedFile(context: Context, fileName: string): Promise<JsonExportOutcome> {
  const rows = await queryAll();
  const json: string = await exportItemsJson();
  const path: string = await pickSaveFile(context, fileName, '.json');
  const bytes: number = writeTextFile(path, json);
  const outcome: JsonExportOutcome = { path: path, bytes: bytes, count: rows.length };
  return outcome;
}

/** 导入前预览文件头（不落库），用于 UI 展示条目数与导出时间。 */
export async function previewJsonFile(context: Context): Promise<JsonPayloadInfo> {
  const path: string = await pickOpenFile(context, '.json');
  const text: string = readTextFile(path);
  return readJsonInfo(text);
}

export async function importJsonFromPickedFile(context: Context, strategy: 'merge' | 'replace'): Promise<JsonImportOutcome> {
  const path: string = await pickOpenFile(context, '.json');
  const text: string = readTextFile(path);
  if (text.trim().length === 0) {
    throw new Error('文件内容为空');
  }
  const result: ImportResult = await importItemsJson(text, strategy);
  const outcome: JsonImportOutcome = {
    path: path,
    imported: result.imported,
    skipped: result.skipped,
    strategy: strategy
  };
  return outcome;
}
