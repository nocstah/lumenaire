import { expect, it } from 'vitest'
import { timeOf } from './kit'

it('reads a time the way people write it', () => {
  const good = { '9': '09:00', '23': '23:00', '930': '09:30', '0930': '09:30', '9:30': '09:30', '9.30 pm': '21:30', '12 am': '00:00', '12pm': '12:00', '11 p.m.': '23:00', ' 07:05 ': '07:05', '00:00': '00:00' }
  for (const [text, time] of Object.entries(good)) expect(timeOf(text), text).toBe(time)
  for (const text of ['', '24:00', '9:60', '13pm', '0am', 'noon', '9:3', '12345']) expect(timeOf(text), text).toBe('')
})
