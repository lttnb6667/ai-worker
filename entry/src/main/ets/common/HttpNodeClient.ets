/*
 * HttpNodeClient.ets —— LlmHttpClient 的真实实现，基于 @kit.NetworkKit 的 http 模块。
 * 仅此文件接触网络 Kit；LlmService 核心保持纯逻辑，便于单测注入假客户端。
 * 权限：需在 module.json5 声明 ohos.permission.INTERNET。
 * 安全：不打印请求头与请求体，避免 apiKey 泄露。
 */

import { http } from '@kit.NetworkKit';
import { LlmHttpClient, LlmHttpRequest, LlmHttpResponse } from './LlmService';

export class NodeHttpClient implements LlmHttpClient {
  async send(request: LlmHttpRequest): Promise<LlmHttpResponse> {
    const client = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: request.headers,
        extraData: request.body,
        connectTimeout: request.connectTimeout,
        readTimeout: request.readTimeout,
        expectDataType: http.HttpDataType.STRING
      };
      const resp = await client.request(request.url, options);
      let body: string = '';
      if (typeof resp.result === 'string') {
        body = resp.result as string;
      } else {
        body = JSON.stringify(resp.result);
      }
      const result: LlmHttpResponse = {
        statusCode: resp.responseCode,
        body: body
      };
      return result;
    } finally {
      client.destroy();
    }
  }
}
