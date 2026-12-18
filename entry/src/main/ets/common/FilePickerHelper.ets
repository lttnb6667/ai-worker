/*
 * FilePickerHelper.ets —— DocumentViewPicker 封装（Picker 免申请文件权限）
 * 真实模式：调系统文件选择器，用户主动选择保存位置/待导入文件；
 * 模拟模式：由调用方 setMockDirectory(应用沙箱 filesDir) 后直接在沙箱读写，便于模拟器自动化演示。
 * 两套迁移通道（JSON / AIDB 快照）共用本文件的选路能力，但序列化逻辑完全隔离在各自 Service 中。
 */

import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { utf8Decode } from './MigrationTypes';

const DOMAIN: number = 0x0000;
const TAG: string = 'FilePickerHelper';

let mockDir: string = '';
let lastSavedPath: string = '';
// 按后缀分别记录最近一次保存路径：JSON 与 AIDB 快照各自独立，互不覆盖。
let lastSavedBySuffix: Record<string, string> = {};

export function setMockDirectory(dir: string): void {
  mockDir = dir;
}

export function clearMockDirectory(): void {
  mockDir = '';
}

export function isMockMode(): boolean {
  return mockDir.length > 0;
}

export function getLastSavedPath(): string {
  return lastSavedPath;
}

function mockPath(fileName: string): string {
  return mockDir.length > 0 ? mockDir + '/' + fileName : fileName;
}

/** 创建（或清空）目标文件，保证后续写入可用。 */
function touchFile(path: string): void {
  const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  fs.closeSync(file.fd);
}

/**
 * 选择保存位置。返回可直接用于 fs 写入的 path/uri。
 * 用户取消时抛错（调用方捕获后提示“已取消”）。
 */
export async function pickSaveFile(context: Context, fileName: string, suffix: string): Promise<string> {
  if (isMockMode()) {
    const path = mockPath(fileName);
    touchFile(path);
    lastSavedPath = path;
    lastSavedBySuffix[suffix] = path;
    return path;
  }
  const options = new picker.DocumentSaveOptions();
  options.newFileNames = [fileName];
  const documentPicker = new picker.DocumentViewPicker(context);
  const uris: string[] = await documentPicker.save(options);
  if (uris.length === 0) {
    throw new Error('未选择保存位置');
  }
  lastSavedPath = uris[0];
  lastSavedBySuffix[suffix] = uris[0];
  return uris[0];
}

/** 选择待读取文件；fileSuffixFilters 形如 ['.json']。 */
export async function pickOpenFile(context: Context, suffix: string): Promise<string> {
  if (isMockMode()) {
    const saved: string | undefined = lastSavedBySuffix[suffix];
    if (saved === undefined || saved.length === 0) {
      throw new Error('演示模式下暂无已导出的 ' + suffix + ' 文件，请先导出');
    }
    return saved;
  }
  const options = new picker.DocumentSelectOptions();
  options.maxSelectNumber = 1;
  options.fileSuffixFilters = [suffix];
  const documentPicker = new picker.DocumentViewPicker(context);
  const uris: string[] = await documentPicker.select(options);
  if (uris.length === 0) {
    throw new Error('未选择文件');
  }
  return uris[0];
}

export function writeTextFile(path: string, text: string): number {
  const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  try {
    const written: number = fs.writeSync(file.fd, text);
    return written;
  } finally {
    fs.closeSync(file.fd);
  }
}

export function readTextFile(path: string): string {
  const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
  try {
    const stat = fs.statSync(file.fd);
    const buffer = new ArrayBuffer(stat.size);
    const read = fs.readSync(file.fd, buffer);
    if (read <= 0) {
      return '';
    }
    return utf8Decode(new Uint8Array(buffer.slice(0, read)));
  } finally {
    fs.closeSync(file.fd);
  }
}

export function writeBinaryFile(path: string, data: Uint8Array): number {
  const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  try {
    const written: number = fs.writeSync(file.fd, data.buffer);
    return written;
  } finally {
    fs.closeSync(file.fd);
  }
}

export function readBinaryFile(path: string): Uint8Array {
  const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
  try {
    const stat = fs.statSync(file.fd);
    const buffer = new ArrayBuffer(stat.size);
    const read = fs.readSync(file.fd, buffer);
    if (read <= 0) {
      return new Uint8Array(0);
    }
    return new Uint8Array(buffer.slice(0, read));
  } finally {
    fs.closeSync(file.fd);
  }
}

export function describeFile(path: string): string {
  try {
    const stat = fs.statSync(path);
    hilog.info(DOMAIN, TAG, 'file size=%{public}d', stat.size);
    return stat.size + ' 字节';
  } catch (error) {
    return '未知大小';
  }
}
