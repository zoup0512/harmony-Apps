import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { FileItem, SortMode } from '../model/FileItem';

export class FileRepository {
  private context: common.UIAbilityContext;
  readonly rootPath: string;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.rootPath = `${context.filesDir}/MaterialFiles`;
    this.ensureDirectory(this.rootPath);
  }

  ensureDirectory(path: string): void {
    try {
      if (!fs.accessSync(path)) {
        fs.mkdirSync(path);
      }
    } catch (_error) {
      try {
        fs.mkdirSync(path);
      } catch (_ignored) {
      }
    }
  }

  list(path: string, sortMode: SortMode, query: string = ''): Array<FileItem> {
    const result: Array<FileItem> = [];
    const names = fs.listFileSync(path);
    const normalized = query.trim().toLowerCase();
    names.forEach((name: string) => {
      if (normalized.length > 0 && !name.toLowerCase().includes(normalized)) {
        return;
      }
      const childPath = `${path}/${name}`;
      const stat = fs.statSync(childPath);
      result.push(new FileItem(name, childPath, stat.isDirectory(), stat.size, stat.mtime));
    });
    result.sort((left: FileItem, right: FileItem): number => {
      if (left.isDirectory !== right.isDirectory) {
        return left.isDirectory ? -1 : 1;
      }
      if (sortMode === SortMode.NAME_DESC) {
        return right.name.localeCompare(left.name);
      }
      if (sortMode === SortMode.TIME_DESC) {
        return right.modifiedTime - left.modifiedTime;
      }
      if (sortMode === SortMode.SIZE_DESC) {
        return right.size - left.size;
      }
      return left.name.localeCompare(right.name);
    });
    return result;
  }

  createFolder(parent: string, name: string): void {
    const safeName = this.safeName(name);
    if (safeName.length === 0) {
      throw new Error('文件夹名称不能为空');
    }
    fs.mkdirSync(this.uniquePath(parent, safeName));
  }

  createTextFile(parent: string, name: string): void {
    const safeName = this.safeName(name);
    if (safeName.length === 0) {
      throw new Error('文件名不能为空');
    }
    const target = this.uniquePath(parent, safeName);
    const file = fs.openSync(target, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
    fs.closeSync(file.fd);
  }

  rename(path: string, newName: string): string {
    const safeName = this.safeName(newName);
    if (safeName.length === 0) {
      throw new Error('名称不能为空');
    }
    const parent = path.substring(0, path.lastIndexOf('/'));
    const target = `${parent}/${safeName}`;
    if (fs.accessSync(target)) {
      throw new Error('目标名称已存在');
    }
    fs.moveFileSync(path, target);
    return target;
  }

  remove(path: string): void {
    const stat = fs.statSync(path);
    if (stat.isDirectory()) {
      fs.listFileSync(path).forEach((name: string) => {
        this.remove(`${path}/${name}`);
      });
      fs.rmdirSync(path);
      return;
    }
    fs.unlinkSync(path);
  }

  copy(source: string, targetDirectory: string, cut: boolean): void {
    const name = source.substring(source.lastIndexOf('/') + 1);
    const target = this.uniquePath(targetDirectory, name);
    if (cut) {
      fs.moveFileSync(source, target);
      return;
    }
    this.copyRecursive(source, target);
  }

  private copyRecursive(source: string, target: string): void {
    const stat = fs.statSync(source);
    if (stat.isDirectory()) {
      fs.mkdirSync(target);
      fs.listFileSync(source).forEach((name: string) => {
        this.copyRecursive(`${source}/${name}`, `${target}/${name}`);
      });
      return;
    }
    fs.copyFileSync(source, target);
  }

  async pickAndImport(parent: string): Promise<number> {
    const documentPicker = new picker.DocumentViewPicker(this.context);
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 20;
    const uris = await documentPicker.select(options);
    let imported = 0;
    for (let index = 0; index < uris.length; index++) {
      const displayName = `导入文件_${Date.now()}_${index + 1}`;
      const target = this.uniquePath(parent, displayName);
      const source: fs.File = await fs.open(uris[index], fs.OpenMode.READ_ONLY);
      try {
        const destination: fs.File = await fs.open(target, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
        try {
          await fs.copyFile(source.fd, destination.fd);
          imported++;
        } finally {
          await fs.close(destination);
        }
      } finally {
        await fs.close(source);
      }
    }
    return imported;
  }

  async exportFile(path: string): Promise<void> {
    const name = path.substring(path.lastIndexOf('/') + 1);
    const documentPicker = new picker.DocumentViewPicker(this.context);
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [name];
    const uris = await documentPicker.save(options);
    if (uris.length === 0) {
      return;
    }
    let source: fs.File | undefined = undefined;
    let destination: fs.File | undefined = undefined;
    try {
      source = fs.openSync(path, fs.OpenMode.READ_ONLY);
      destination = fs.openSync(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      fs.copyFileSync(source.fd, destination.fd);
    } finally {
      if (source !== undefined) {
        fs.closeSync(source.fd);
      }
      if (destination !== undefined) {
        fs.closeSync(destination.fd);
      }
    }
  }

  isRoot(path: string): boolean {
    return path === this.rootPath;
  }

  parent(path: string): string {
    if (this.isRoot(path)) {
      return path;
    }
    return path.substring(0, path.lastIndexOf('/'));
  }

  private safeName(name: string): string {
    return name.trim().replaceAll('/', '_').replaceAll('\\', '_');
  }

  private uniquePath(parent: string, name: string): string {
    let target = `${parent}/${name}`;
    if (!fs.accessSync(target)) {
      return target;
    }
    const dot = name.lastIndexOf('.');
    const stem = dot > 0 ? name.substring(0, dot) : name;
    const extension = dot > 0 ? name.substring(dot) : '';
    let index = 1;
    while (fs.accessSync(`${parent}/${stem} (${index})${extension}`)) {
      index++;
    }
    return `${parent}/${stem} (${index})${extension}`;
  }
}
