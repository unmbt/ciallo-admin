import { describe, expect, it } from 'vitest'
import { optionalText, requiredSelect, requiredText } from '@/utils/form-rules'

describe('utils/form-rules', () => {
  it('requiredText creates required whitespace rule with defaults and optional length constraints', () => {
    expect(requiredText('用户名')).toEqual([
      {
        required: true,
        whitespace: true,
        message: '请输入用户名',
        trigger: 'blur',
      },
    ])

    expect(requiredText('编码', {
      min: 2,
      max: 32,
      trigger: ['blur', 'input'],
      key: 'code',
      message: '编码必填',
    })).toEqual([
      {
        key: 'code',
        required: true,
        whitespace: true,
        message: '编码必填',
        trigger: ['blur', 'input'],
      },
      {
        key: 'code',
        min: 2,
        max: 32,
        message: '长度在 2 到 32 个字符',
        trigger: ['blur', 'input'],
      },
    ])

    expect(requiredText('昵称', { max: 20 })[1]).toEqual({
      max: 20,
      message: '长度不能超过 20 个字符',
      trigger: 'blur',
    })

    expect(requiredText('密钥', { min: 8 })[1]).toEqual({
      min: 8,
      message: '长度不能少于 8 个字符',
      trigger: 'blur',
    })
  })

  it('optionalText returns empty list when unconstrained and a single length rule otherwise', () => {
    expect(optionalText({})).toEqual([])
    expect(optionalText({ max: 100 })).toEqual([
      { max: 100, message: '长度不能超过 100 个字符', trigger: 'blur' },
    ])
    expect(optionalText({
      min: 0,
      max: 10,
      key: 'remark',
      trigger: 'input',
    })).toEqual([
      {
        key: 'remark',
        min: 0,
        max: 10,
        message: '长度在 0 到 10 个字符',
        trigger: 'input',
      },
    ])
    expect(optionalText({ min: 3 })).toEqual([
      { min: 3, message: '长度不能少于 3 个字符', trigger: 'blur' },
    ])
  })

  it('requiredSelect creates change-triggered required rule and optional max rule', () => {
    expect(requiredSelect('角色')).toEqual([
      {
        required: true,
        message: '请选择角色',
        trigger: 'change',
      },
    ])

    expect(requiredSelect('状态', {
      max: 16,
      key: 'status',
      message: '必选状态',
      trigger: ['change', 'blur'],
    })).toEqual([
      {
        key: 'status',
        required: true,
        message: '必选状态',
        trigger: ['change', 'blur'],
      },
      {
        key: 'status',
        max: 16,
        message: '长度不能超过 16 个字符',
        trigger: ['change', 'blur'],
      },
    ])
  })
})
