export interface Diagnostic {
  start: number;
  length: number;
  code: number;
  messageText: string;
}

export declare function transform(source: string): {
  text: string;
  extension: ".ts";
  diagnostics?: Diagnostic[];
};
